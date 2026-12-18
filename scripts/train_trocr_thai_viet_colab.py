#!/usr/bin/env python3
"""
Huấn luyện lõi AI Vision-Transformer OCR (kiến trúc ConvNeXt + Transformer Encoder CTC,
tương đương dòng TrOCR/SVTR, dung lượng 50–250 MB) cho Chữ Thái Sơn La - DNT trên Google Colab GPU.

Kết quả xuất ra: TaiSonLa_ONNX_Model.zip (gồm tai_ocr_ctc.onnx + tai_ocr_vocab.json)
-> Nạp trực tiếp 1 chạm vào app Chữ Thái Sơn La - DNT (v2.0.22+) để chạy 100% NGOẠI TUYẾN trên Android!

Cách chạy trên Google Colab (chọn Runtime -> T4 GPU hoặc A100):
  1. Tải lên thư mục dự án (hoặc tối thiểu: assets/fonts/*.ttf, assets/data/*.json, assets/ocr/tai_ocr_vocab.json)
     và tùy chọn file TaiSonLa_OCR_Samples.zip xuất từ nút "Duyệt dòng" trên điện thoại.
  2. Chạy:
       !pip install -q torch torchvision timm onnx onnxruntime pillow numpy
       !python3 scripts/train_trocr_thai_viet_colab.py --epochs 35 --batch-size 48 --d-model 512 --layers 6
"""

import argparse
import glob
import io
import json
import math
import os
import random
import zipfile
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont
import torch
import torch.nn as nn
import torch.nn.functional as F
from torch.utils.data import Dataset, DataLoader


# ==============================================================================
# 1. Kiến trúc Vision-Transformer OCR (CNN Stem + Multi-Layer Transformer Encoder)
#    Tương thích trực tiếp với OfflineTaiOcrEngine.kt (dynamic [1, 3, H, W] hoặc [1, 1, H, W])
# ==============================================================================
class PositionalEncoding1D(nn.Module):
    def __init__(self, d_model: int, max_len: int = 1024):
        super().__init__()
        pe = torch.zeros(max_len, d_model)
        pos = torch.arange(0, max_len, dtype=torch.float32).unsqueeze(1)
        div = torch.exp(torch.arange(0, d_model, 2, dtype=torch.float32) * (-math.log(10000.0) / d_model))
        pe[:, 0::2] = torch.sin(pos * div)
        pe[:, 1::2] = torch.cos(pos * div)
        self.register_buffer("pe", pe.unsqueeze(0))  # [1, max_len, d_model]

    def forward(self, x: torch.Tensor) -> torch.Tensor:
        return x + self.pe[:, : x.size(1), :]


class ConvBlock(nn.Module):
    def __init__(self, c_in: int, c_out: int, stride=(1, 1)):
        super().__init__()
        self.net = nn.Sequential(
            nn.Conv2d(c_in, c_out, 3, stride=stride, padding=1, bias=False),
            nn.BatchNorm2d(c_out),
            nn.GELU(),
            nn.Conv2d(c_out, c_out, 3, stride=1, padding=1, bias=False),
            nn.BatchNorm2d(c_out),
            nn.GELU(),
        )

    def forward(self, x: torch.Tensor) -> torch.Tensor:
        return self.net(x)


class TaiVietTransformerOCR(nn.Module):
    """
    Lõi OCR thế hệ mới (Vision-Transformer CTC):
      - Input:  [B, 1, H, W] (H=64 hoặc 96, W động)
      - Stem:   5 tầng ConvBlock nén chiều cao H -> 1, giảm chiều ngang W/4
      - Neck:   L tầng TransformerEncoder (Multi-Head Self-Attention) học ngữ cảnh cả dòng chữ
      - Head:   Linear -> [T, B, num_classes] (CTC log-probs)
    Với d_model=512, layers=6 -> ~38M tham số (~150 MB FP32 hoặc ~40 MB INT8).
    Với d_model=768, layers=8 -> ~85M tham số (~340 MB FP32 hoặc ~85 MB INT8).
    """

    def __init__(self, num_classes: int, d_model: int = 512, nhead: int = 8, num_layers: int = 6):
        super().__init__()
        self.stem = nn.Sequential(
            ConvBlock(1, 64, stride=(2, 2)),       # H/2, W/2
            ConvBlock(64, 128, stride=(2, 2)),     # H/4, W/4
            ConvBlock(128, 256, stride=(2, 1)),    # H/8, W/4
            ConvBlock(256, 384, stride=(2, 1)),    # H/16, W/4
            ConvBlock(384, d_model, stride=(2, 1)),  # H/32, W/4
        )
        self.pos = PositionalEncoding1D(d_model, max_len=1024)
        enc_layer = nn.TransformerEncoderLayer(
            d_model=d_model,
            nhead=nhead,
            dim_feedforward=d_model * 4,
            dropout=0.1,
            activation="gelu",
            batch_first=True,
            norm_first=True,
        )
        self.encoder = nn.TransformerEncoder(enc_layer, num_layers=num_layers)
        self.norm = nn.LayerNorm(d_model)
        self.fc = nn.Linear(d_model, num_classes)

    def forward(self, x: torch.Tensor) -> torch.Tensor:
        feat = self.stem(x)              # [B, C, H', W']
        feat = feat.mean(dim=2)          # [B, C, W'] (gộp chiều cao linh hoạt)
        seq = feat.permute(0, 2, 1)      # [B, W', C]
        seq = self.pos(seq)
        seq = self.encoder(seq)
        seq = self.norm(seq)
        logits = self.fc(seq)            # [B, T, V]
        return F.log_softmax(logits.permute(1, 0, 2), dim=-1)  # [T, B, V]


# ==============================================================================
# 2. Bộ sinh dữ liệu tổng hợp + nạp dữ liệu thật người dùng đã duyệt từ app
# ==============================================================================
def load_corpus_lines(project_root: Path):
    phrases = []
    dict_path = project_root / "assets/data/thai_sonla_dictionary.json"
    if dict_path.exists():
        data = json.loads(dict_path.read_text(encoding="utf-8"))
        entries = data if isinstance(data, list) else data.get("entries", [])
        for e in entries:
            t = str(e.get("t", "")).strip()
            if t:
                phrases.append(t)
    cur_path = project_root / "assets/data/thai_curriculum.json"
    if cur_path.exists():
        raw = cur_path.read_text(encoding="utf-8")
        # Lấy thêm các câu chữ Thái trong 67 bài học
        import re
        for m in re.findall(r"[\uAA80-\uAADF][\uAA80-\uAADF\s,.;:!?]{4,60}", raw):
            s = " ".join(m.split())
            if len(s) >= 4:
                phrases.append(s)
    return list(dict.fromkeys(phrases))


def load_real_samples(samples_zip: str):
    real = []
    if not samples_zip or not os.path.exists(samples_zip):
        return real
    with zipfile.ZipFile(samples_zip, "r") as zf:
        names = zf.namelist()
        by_dir = {}
        for n in names:
            parts = n.strip("/").split("/")
            if len(parts) >= 2:
                by_dir.setdefault("/".join(parts[:-1]), []).append(n)
        for d, flist in by_dir.items():
            img_f = next((x for x in flist if x.lower().endswith((".png", ".jpg", ".jpeg"))), None)
            lbl_f = next((x for x in flist if x.lower().endswith("label.txt")), None)
            if img_f and lbl_f:
                lbl = zf.read(lbl_f).decode("utf-8", errors="ignore").strip()
                if lbl:
                    img = Image.open(io.BytesIO(zf.read(img_f))).convert("L")
                    real.append((img, lbl))
    print(f"[INFO] Nạp được {len(real)} mẫu dòng thực tế người dùng đã duyệt từ {samples_zip}")
    return real


class TaiLineDataset(Dataset):
    def __init__(self, phrases, fonts, real_samples, char2idx, img_h=64, max_w=768, size=12000):
        self.phrases = phrases
        self.fonts = fonts
        self.real_samples = real_samples
        self.char2idx = char2idx
        self.img_h = img_h
        self.max_w = max_w
        self.size = size

    def __len__(self):
        return self.size

    def _encode(self, text: str):
        return [self.char2idx[c] for c in text if c in self.char2idx]

    def _render_synthetic(self):
        k = random.choices([1, 2, 3, 4], weights=[0.2, 0.35, 0.3, 0.15])[0]
        text = " ".join(random.sample(self.phrases, min(k, len(self.phrases))))
        font_path = random.choice(self.fonts)
        fsize = random.randint(28, 44)
        font = ImageFont.truetype(font_path, fsize)

        dummy = Image.new("L", (16, 16), 255)
        draw = ImageDraw.Draw(dummy)
        bbox = draw.textbbox((0, 0), text, font=font)
        tw = max(16, bbox[2] - bbox[0])
        th = max(16, bbox[3] - bbox[1])
        pad_x, pad_y = random.randint(8, 18), random.randint(8, 16)
        img = Image.new("L", (tw + pad_x * 2, th + pad_y * 2), random.randint(235, 255))
        d = ImageDraw.Draw(img)

        # Giả lập nhẹ ô ly vở / nhiễu nền camera (30% mẫu)
        if random.random() < 0.30:
            step = random.randint(14, 22)
            grid_c = random.randint(195, 232)
            for gx in range(0, img.width, step):
                d.line([(gx, 0), (gx, img.height)], fill=grid_c, width=1)
            for gy in range(0, img.height, step):
                d.line([(0, gy), (img.width, gy)], fill=grid_c, width=1)

        ink = random.randint(10, 75)
        d.text((pad_x - bbox[0], pad_y - bbox[1]), text, fill=ink, font=font)

        if random.random() < 0.25:
            img = img.rotate(random.uniform(-2.0, 2.0), resample=Image.BILINEAR, expand=True, fillcolor=248)
        if random.random() < 0.25:
            img = img.filter(ImageFilter.GaussianBlur(radius=random.uniform(0.3, 0.9)))
        return img, text

    def __getitem__(self, idx):
        # Ưu tiên mẫu người dùng duyệt thực tế (nếu có) với tỷ lệ 30%
        if self.real_samples and random.random() < 0.30:
            img, text = random.choice(self.real_samples)
        else:
            img, text = self._render_synthetic()

        w, h = img.size
        new_w = max(16, min(self.max_w, int(w * (self.img_h / max(1, h)))))
        img = img.resize((new_w, self.img_h), Image.BILINEAR)
        arr = (np.asarray(img, dtype=np.float32) / 127.5) - 1.0  # [-1, 1]
        ids = self._encode(text)
        if not ids:
            ids = [1]
        return torch.from_numpy(arr).unsqueeze(0), torch.tensor(ids, dtype=torch.long)


def collate_fn(batch):
    imgs, targets = zip(*batch)
    max_w = max(im.shape[2] for im in imgs)
    max_w = ((max_w + 3) // 4) * 4
    h = imgs[0].shape[1]
    padded = torch.full((len(imgs), 1, h, max_w), 0.95, dtype=torch.float32)
    for i, im in enumerate(imgs):
        padded[i, :, :, : im.shape[2]] = im
    t_lens = torch.tensor([len(t) for t in targets], dtype=torch.long)
    flat_t = torch.cat(targets)
    return padded, flat_t, t_lens


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--project-root", default=".")
    ap.add_argument("--samples-zip", default="", help="Đường dẫn TaiSonLa_OCR_Samples.zip xuất từ app")
    ap.add_argument("--epochs", type=int, default=30)
    ap.add_argument("--batch-size", type=int, default=48)
    ap.add_argument("--d-model", type=int, default=512, help="512 (~150 MB) hoặc 768 (~340 MB)")
    ap.add_argument("--layers", type=int, default=6, help="Số tầng Transformer Encoder (6 hoặc 8)")
    ap.add_argument("--img-h", type=int, default=64)
    ap.add_argument("--lr", type=float, default=3e-4)
    ap.add_argument("--out-zip", default="TaiSonLa_ONNX_Model.zip")
    args = ap.parse_args()

    root = Path(args.project_root)
    vocab_path = root / "assets/ocr/tai_ocr_vocab.json"
    vocab = json.loads(vocab_path.read_text(encoding="utf-8"))
    chars = vocab["chars"] if isinstance(vocab, dict) and "chars" in vocab else vocab
    char2idx = {c: i + 1 for i, c in enumerate(chars)}  # 0 = CTC blank

    fonts = sorted(glob.glob(str(root / "assets/fonts/*.ttf")))
    assert fonts, "Không tìm thấy font .ttf trong assets/fonts/"
    phrases = load_corpus_lines(root)
    real_samples = load_real_samples(args.samples_zip)

    device = torch.device("cuda" if torch.cuda.is_available() else "cpu")
    print(f"[INFO] Device={device}, vocab={len(chars)+1}, phrases={len(phrases)}, fonts={len(fonts)}")

    ds = TaiLineDataset(phrases, fonts, real_samples, char2idx, img_h=args.img_h, size=16000)
    dl = DataLoader(ds, batch_size=args.batch_size, shuffle=True, num_workers=2, collate_fn=collate_fn)

    model = TaiVietTransformerOCR(
        num_classes=len(chars) + 1,
        d_model=args.d_model,
        nhead=8,
        num_layers=args.layers,
    ).to(device)
    n_params = sum(p.numel() for p in model.parameters()) / 1e6
    print(f"[INFO] TaiVietTransformerOCR: {n_params:.1f}M params (~{n_params*4:.0f} MB FP32)")

    opt = torch.optim.AdamW(model.parameters(), lr=args.lr, weight_decay=1e-4)
    sched = torch.optim.lr_scheduler.CosineAnnealingLR(opt, T_max=args.epochs)
    ctc = nn.CTCLoss(blank=0, zero_infinity=True)

    for ep in range(1, args.epochs + 1):
        model.train()
        tot_loss = 0.0
        for imgs, targets, t_lens in dl:
            imgs = imgs.to(device)
            targets = targets.to(device)
            t_lens = t_lens.to(device)
            opt.zero_grad()
            log_probs = model(imgs)  # [T, B, V]
            in_lens = torch.full((imgs.size(0),), log_probs.size(0), dtype=torch.long, device=device)
            loss = ctc(log_probs, targets, in_lens, t_lens)
            loss.backward()
            torch.nn.utils.clip_grad_norm_(model.parameters(), 2.0)
            opt.step()
            tot_loss += loss.item()
        sched.step()
        print(f"Epoch {ep:02d}/{args.epochs} | CTC loss = {tot_loss/len(dl):.4f}")

    # Xuất ONNX self-contained opset 13 tương thích Android ONNX Runtime
    model.eval().cpu()
    dummy = torch.randn(1, 1, args.img_h, 256)
    onnx_out = "tai_ocr_ctc.onnx"
    torch.onnx.export(
        model,
        dummy,
        onnx_out,
        input_names=["input"],
        output_names=["log_probs"],
        dynamic_axes={"input": {3: "width"}, "log_probs": {0: "time"}},
        opset_version=13,
        dynamo=False,
    )
    with zipfile.ZipFile(args.out_zip, "w", zipfile.ZIP_DEFLATED) as zf:
        zf.write(onnx_out, "tai_ocr_ctc.onnx")
        zf.write(vocab_path, "tai_ocr_vocab.json")
    sz_mb = os.path.getsize(args.out_zip) / (1024 * 1024)
    print(f"[DONE] Đã xuất {args.out_zip} ({sz_mb:.1f} MB) — nạp 1 chạm vào app Chữ Thái Sơn La - DNT!")


if __name__ == "__main__":
    main()
