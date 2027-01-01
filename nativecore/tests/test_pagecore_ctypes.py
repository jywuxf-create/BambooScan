# -*- coding: utf-8 -*-
"""pagecore.dll 全导出 C ABI 系统测试（ctypes）。

运行：python nativecore/tests/test_pagecore_ctypes.py
输出到 nativecore/tests/out/ctypes/，并生成 ctypes_report.json。
"""
import ctypes as C
import json
import os
import shutil
import sys
import time
import zipfile
from pathlib import Path

from PIL import Image, ImageDraw

ROOT = Path(r"M:\Scanner")
DLL_PATH = ROOT / "nativecore" / "lib" / "x86_64-win64" / "pagecore.dll"
PORTABLE = ROOT / "release" / "windows" / "v1.0.0" / "竹子扫描-v1.0.0-win64"
SAMPLE_PDF = ROOT / "desktop" / "sample_pages.pdf"
OUT = ROOT / "nativecore" / "tests" / "out" / "ctypes"
SMOKE_OUT = ROOT / "nativecore" / "tests" / "out"

for d in (DLL_PATH.parent, PORTABLE):
    if d.exists():
        os.add_dll_directory(str(d))
        os.environ["PATH"] = str(d) + os.pathsep + os.environ["PATH"]

if OUT.exists():
    shutil.rmtree(OUT, ignore_errors=True)
OUT.mkdir(parents=True, exist_ok=True)

lib = C.WinDLL(str(DLL_PATH))

PSTR = C.c_char_p
PVOID = C.c_void_p
I32 = C.c_int32
U8 = C.c_ubyte


class PcQuad(C.Structure):
    _fields_ = [("pts", C.c_double * 8)]


class PcCorrectionSettings(C.Structure):
    _fields_ = [
        ("mode", I32), ("manual_angle", C.c_double), ("margin_px", I32),
        ("auto_crop", I32), ("target_width", I32), ("fill_white", I32),
        ("remove_background", I32), ("auto_rotate", I32), ("deskew_enabled", I32),
    ]


class PcDewarpSettings(C.Structure):
    _fields_ = [("strength", C.c_double), ("auto_crop", I32),
                ("margin_px", I32), ("fill_white", I32)]


class PcBatchOptions(C.Structure):
    _fields_ = [
        ("input_path", PSTR), ("output_dir", PSTR), ("file_prefix", PSTR),
        ("settings", PcCorrectionSettings), ("enable_dewarp", I32),
        ("merge_to_pdf", I32), ("thread_count", I32),
    ]


class PcStampOptions(C.Structure):
    _fields_ = [
        ("image_path", PSTR), ("size_mm", C.c_double), ("rotation_deg", C.c_double),
        ("opacity_pct", I32), ("white_transparent", I32), ("random_jitter", I32),
        ("page_mode", I32), ("center_x", C.c_double), ("center_y", C.c_double),
        ("page_range", PSTR), ("ride_mode", I32), ("ride_edge", I32),
        ("ride_pos_pct", I32), ("max_splits", I32), ("sign_date_enabled", I32),
        ("sign_date_text", PSTR),
    ]


class PcPoint(C.Structure):
    _fields_ = [("x", I32), ("y", I32)]


CB_PROGRESS = C.CFUNCTYPE(None, PVOID, I32, I32, PSTR)

# 63 个 C ABI 导出全部绑定
B = {}

def bind(name, restype, *argtypes):
    f = getattr(lib, name)
    f.restype = restype
    f.argtypes = list(argtypes)
    B[name] = f
    return f


bind("pc_version", PSTR)
bind("pc_init", I32)
bind("pc_shutdown", None)
bind("pc_free", None, PVOID)
bind("pc_image_load_file", I32, PSTR, C.POINTER(PVOID), C.POINTER(PSTR))
bind("pc_image_from_buffer", I32, C.POINTER(U8), I32, I32, I32, I32, C.POINTER(PVOID), C.POINTER(PSTR))
bind("pc_image_info", I32, PVOID, C.POINTER(I32), C.POINTER(I32), C.POINTER(I32))
bind("pc_image_width", I32, PVOID)
bind("pc_image_height", I32, PVOID)
bind("pc_image_to_buffer", I32, PVOID, C.POINTER(U8), I32, I32, I32)
bind("pc_image_free", None, PVOID)
bind("pc_doc_load", I32, PSTR, PSTR, C.POINTER(PVOID), C.POINTER(I32), C.POINTER(PSTR))
bind("pc_doc_page_count", I32, PVOID)
bind("pc_doc_get_page", I32, PVOID, I32, C.POINTER(PVOID))
bind("pc_doc_free", None, PVOID)
bind("pc_default_quad", I32, I32, I32, I32, C.POINTER(PcQuad))
bind("pc_quad_skew_angle", C.c_double, C.POINTER(PcQuad))
bind("pc_detect_page_turn", I32, PVOID, C.POINTER(I32))
bind("pc_estimate_skew", I32, PVOID, C.POINTER(C.c_double))
bind("pc_rotate90", I32, PVOID, I32, C.POINTER(PVOID), C.POINTER(PSTR))
bind("pc_auto_detect_quad", I32, PVOID, C.POINTER(PcQuad))
bind("pc_deskew", I32, PVOID, C.c_double, C.POINTER(PcCorrectionSettings), C.POINTER(PVOID), C.POINTER(PSTR))
bind("pc_perspective", I32, PVOID, C.POINTER(PcQuad), C.POINTER(PcCorrectionSettings), C.POINTER(PVOID), C.POINTER(PSTR))
bind("pc_remove_background", I32, PVOID, C.POINTER(PcQuad), C.POINTER(PcCorrectionSettings), C.POINTER(PVOID), C.POINTER(PSTR))
bind("pc_correct_image", I32, PVOID, C.POINTER(PcQuad), C.POINTER(PcCorrectionSettings),
     C.POINTER(PVOID), C.POINTER(PcQuad), C.POINTER(C.c_double), C.POINTER(PSTR))
bind("pc_dewarp_estimate", I32, PVOID, C.POINTER(PVOID), C.POINTER(PSTR))
bind("pc_dewarp_apply", I32, PVOID, PVOID, C.POINTER(PcDewarpSettings), C.POINTER(PVOID), C.POINTER(PSTR))
bind("pc_dewarp_free", None, PVOID)
bind("pc_export_image", I32, PVOID, PSTR, C.POINTER(PSTR))
bind("pc_export_pdf", I32, C.POINTER(PVOID), I32, PSTR, C.c_double, C.POINTER(PSTR))
bind("pc_batch_run", I32, C.POINTER(PcBatchOptions), CB_PROGRESS, PVOID, C.POINTER(PSTR))
bind("pc_ocr_find", I32, C.POINTER(PSTR), C.POINTER(PSTR), C.POINTER(PSTR))
bind("pc_ocr_set_search_dir", None, PSTR)
bind("pc_ocr_image", I32, PVOID, PSTR, C.POINTER(PSTR), C.POINTER(PSTR))
bind("pc_ocr_analyze", I32, PSTR, C.POINTER(PSTR))
bind("pc_table_export", I32, PSTR, PSTR, PSTR, I32, C.POINTER(PSTR))
bind("pc_archive_default_root", I32, C.POINTER(PSTR))
bind("pc_archive_categories", I32, PSTR, C.POINTER(PSTR), C.POINTER(PSTR))
bind("pc_archive_suggest", I32, PSTR, PSTR, C.POINTER(PSTR), C.POINTER(PSTR))
bind("pc_archive_list", I32, PSTR, C.POINTER(PSTR), C.POINTER(PSTR))
bind("pc_archive_add", I32, PSTR, PSTR, PSTR, PSTR, C.POINTER(PVOID), I32, C.POINTER(PSTR), C.POINTER(PSTR))
bind("pc_archive_delete", I32, PSTR, PSTR, C.POINTER(PSTR))
bind("pc_archive_move", I32, PSTR, PSTR, PSTR, C.POINTER(PSTR), C.POINTER(PSTR))
bind("pc_make_thumbnail", I32, PVOID, I32, I32, C.POINTER(PVOID), C.POINTER(PSTR))
bind("pc_stamp_default_options", None, I32, C.POINTER(PcStampOptions))
bind("pc_stamp_load_master", I32, PSTR, I32, C.POINTER(PVOID), C.POINTER(PSTR))
bind("pc_stamp_free_master", None, PVOID)
bind("pc_stamp_page_has", I32, I32, I32, C.POINTER(PcStampOptions))
bind("pc_stamp_render_page", I32, PVOID, I32, I32, PVOID, C.POINTER(PcStampOptions), C.POINTER(PVOID), C.POINTER(PSTR))
bind("pc_text_render_available", I32)
bind("pc_text_mark", I32, PVOID, PSTR, I32, I32, I32, C.POINTER(PVOID), C.POINTER(PSTR))
bind("pc_text_mark_at", I32, PVOID, PSTR, I32, I32, I32, I32, C.POINTER(PVOID), C.POINTER(PSTR))
bind("pc_seal_mark", I32, PVOID, PSTR, PSTR, I32, I32, C.POINTER(PVOID), C.POINTER(PSTR))
bind("pc_text_seal_png", I32, PSTR, PSTR, PSTR, C.POINTER(PSTR))
bind("pc_stamp_compose_date", I32, PVOID, PSTR, C.POINTER(PVOID), C.POINTER(PSTR))
bind("pc_invoice_build_pdf", I32, C.POINTER(PSTR), I32, I32, I32, PSTR, C.POINTER(PSTR))
bind("pc_mark_line", I32, PVOID, I32, I32, I32, I32, I32, I32, I32, C.POINTER(PVOID), C.POINTER(PSTR))
bind("pc_mark_rect", I32, PVOID, I32, I32, I32, I32, I32, I32, C.POINTER(PVOID), C.POINTER(PSTR))
bind("pc_mark_ellipse", I32, PVOID, I32, I32, I32, I32, I32, I32, C.POINTER(PVOID), C.POINTER(PSTR))
bind("pc_mark_freehand", I32, PVOID, C.POINTER(PcPoint), I32, I32, I32, C.POINTER(PVOID), C.POINTER(PSTR))
bind("pc_sponsor_qr", I32, C.POINTER(PVOID), C.POINTER(PSTR))
bind("pc_remove_shadow", I32, PVOID, I32, C.POINTER(PVOID), C.POINTER(PSTR))
bind("pc_enhance_filter", I32, PVOID, I32, I32, C.POINTER(PVOID), C.POINTER(PSTR))

RESULTS = []
T0 = time.perf_counter()


def check(name, cond, detail=""):
    ok = bool(cond)
    RESULTS.append({"name": name, "ok": ok, "detail": str(detail)})
    print(("  PASS  " if ok else "  FAIL  ") + name + ((" | " + str(detail)) if detail else ""), flush=True)
    return ok


def s(ptr):
    if isinstance(ptr, bytes):
        return ptr.decode("utf-8", "replace")
    return ptr.value.decode("utf-8", "replace") if ptr.value else ""


def take_err(err):
    v = s(err)
    if err.value:
        B["pc_free"](err)
    return v


def free_img(img):
    if img.value:
        B["pc_image_free"](img)
        img.value = None


def to_bytes(path):
    return str(path).encode("utf-8")


def img_info(img):
    w, h, f = I32(), I32(), I32()
    ok = B["pc_image_info"](img, C.byref(w), C.byref(h), C.byref(f))
    return (ok, w.value, h.value, f.value)


def rgb_buffer(w, h, color=(255, 255, 255)):
    buf = (U8 * (w * h * 3))()
    for i in range(w * h):
        buf[3 * i: 3 * i + 3] = color
    return buf


def export_png(img, name):
    out = OUT / name
    err = PSTR()
    ok = B["pc_export_image"](img, to_bytes(out), C.byref(err))
    e = take_err(err)
    return ok, out, e


def make_test_png():
    """生成带文字与红色方块的测试图，供印章/归档/发票测试使用"""
    im = Image.new("RGB", (400, 300), (255, 255, 255))
    d = ImageDraw.Draw(im)
    d.rectangle([150, 110, 250, 190], fill=(210, 30, 30))
    d.line([(20, 20), (380, 20)], fill=(0, 0, 0), width=2)
    p = OUT / "input_test.png"
    im.save(p)
    return p


print("=== pagecore.dll 全导出 C ABI 系统测试 ===")
print("DLL:", DLL_PATH, " | 样本:", SAMPLE_PDF, flush=True)

# ---- 1. 运行时 ----
print("\n[1] 运行时")
ver = s(B["pc_version"]())
check("pc_version 返回 1.0.0", ver == "1.0.0", ver)
check("pc_init 成功", B["pc_init"]() == 1)
check("pc_text_render_available（Windows）", B["pc_text_render_available"]() == 1)

# ---- 2. 图像 ----
print("\n[2] 图像基础")
test_png = make_test_png()
bad = PVOID()
err = PSTR()
r = B["pc_image_load_file"](to_bytes(OUT / "no_such_file.png"), C.byref(bad), C.byref(err))
e = take_err(err)
check("pc_image_load_file 不存在文件报错", r == 0 and not bad.value and len(e) > 0, e)

img = PVOID()
err = PSTR()
r = B["pc_image_load_file"](to_bytes(test_png), C.byref(img), C.byref(err))
e = take_err(err)
check("pc_image_load_file 加载 PNG", r == 1 and img.value is not None, e)
info = img_info(img)
check("pc_image_info 尺寸与格式", info == (1, 400, 300, 1), info)
check("pc_image_width / height", B["pc_image_width"](img) == 400 and B["pc_image_height"](img) == 300)
check("pc_image_info(NULL) 安全返回 0", B["pc_image_info"](None, C.byref(I32()), C.byref(I32()), C.byref(I32())) == 0)

# 像素读取（RGB24 与 BGRA32）
buf = (U8 * (400 * 300 * 3))()
r = B["pc_image_to_buffer"](img, buf, len(buf), 400 * 3, 0)
check("pc_image_to_buffer RGB24", r == 1 and (buf[0], buf[1], buf[2]) == (255, 255, 255))
bgra = (U8 * (400 * 300 * 4))()
r = B["pc_image_to_buffer"](img, bgra, len(bgra), 400 * 4, 1)
check("pc_image_to_buffer BGRA32", r == 1 and bgra[3] == 255)
check("pc_image_to_buffer 缓冲区不足报错", B["pc_image_to_buffer"](img, buf, 10, 400 * 3, 0) == 0)

raw = rgb_buffer(64, 48, (12, 34, 56))
img2 = PVOID()
err = PSTR()
r = B["pc_image_from_buffer"](raw, 64, 48, 64 * 3, 0, C.byref(img2), C.byref(err))
e = take_err(err)
outbuf = (U8 * (64 * 48 * 3))()
r2 = B["pc_image_to_buffer"](img2, outbuf, len(outbuf), 64 * 3, 0)
check("pc_image_from_buffer / to_buffer 像素一致",
      r == 1 and r2 == 1 and (outbuf[0], outbuf[1], outbuf[2]) == (12, 34, 56), e)
check("pc_image_from_buffer 非法格式返回 0",
      B["pc_image_from_buffer"](raw, 64, 48, 64 * 3, 99, C.byref(PVOID()), C.byref(PSTR())) == 0)
free_img(img2)

# ---- 3. 文档 ----
print("\n[3] PDF 文档")
doc = PVOID()
need_pwd = I32()
err = PSTR()
r = B["pc_doc_load"](to_bytes(SAMPLE_PDF), b"", C.byref(doc), C.byref(need_pwd), C.byref(err))
e = take_err(err)
pages = B["pc_doc_page_count"](doc) if doc.value else 0
check("pc_doc_load 打开样例 PDF", r == 1 and doc.value is not None and pages == 3, f"{e} pages={pages}")
p0 = PVOID()
check("pc_doc_get_page(0)", B["pc_doc_get_page"](doc, 0, C.byref(p0)) == 1 and p0.value is not None)
check("pc_doc_get_page(0) 尺寸", img_info(p0)[1:3] == (800, 1094), img_info(p0))
check("pc_doc_get_page 越界索引返回 0", B["pc_doc_get_page"](doc, 99, C.byref(PVOID())) == 0)
check("pc_doc_get_page 负索引返回 0", B["pc_doc_get_page"](doc, -1, C.byref(PVOID())) == 0)
doc_bad = PVOID()
err = PSTR()
check("pc_doc_load 不存在文件报错",
      B["pc_doc_load"](to_bytes(OUT / "missing.pdf"), b"", C.byref(doc_bad), C.byref(I32()), C.byref(err)) == 0
      and len(take_err(err)) > 0)

# ---- 4. 几何 ----
print("\n[4] 几何")
q = PcQuad()
check("pc_default_quad", B["pc_default_quad"](800, 1094, 20, C.byref(q)) == 1
      and q.pts[0] == 20 and q.pts[2] == 780, list(q.pts))
base = B["pc_quad_skew_angle"](C.byref(q))
check("pc_quad_skew_angle 水平矩形基线 180°", abs(base - 180.0) < 1e-6, round(base, 3))
qs = PcQuad()
qs.pts[:] = [20.0, 20.0, 780.0, 20.0, 800.0, 1074.0, 40.0, 1074.0]
ang = B["pc_quad_skew_angle"](C.byref(qs))
check("pc_quad_skew_angle 倾斜矩形偏离 180°", abs(ang - 180.0) > 0.5, round(ang, 3))

# ---- 5. 校正 ----
print("\n[5] 页面校正")
turn = I32()
check("pc_detect_page_turn", B["pc_detect_page_turn"](p0, C.byref(turn)) == 1 and 0 <= turn.value <= 3, turn.value)
sk = C.c_double()
check("pc_estimate_skew", B["pc_estimate_skew"](p0, C.byref(sk)) == 1 and abs(sk.value) < 90, round(sk.value, 3))
rot = PVOID()
err = PSTR()
r = B["pc_rotate90"](p0, 1, C.byref(rot), C.byref(err))
e = take_err(err)
check("pc_rotate90 尺寸互换", r == 1 and img_info(rot)[1:3] == (1094, 800), e)
free_img(rot)
rot = PVOID()
err = PSTR()
r = B["pc_rotate90"](p0, 2, C.byref(rot), C.byref(err))
check("pc_rotate90 180° 保持尺寸", r == 1 and img_info(rot)[1:3] == (800, 1094), take_err(err))
free_img(rot)
rot = PVOID()
err = PSTR()
r = B["pc_rotate90"](p0, 3, C.byref(rot), C.byref(err))
check("pc_rotate90 270° 尺寸互换", r == 1 and img_info(rot)[1:3] == (1094, 800), take_err(err))
free_img(rot)
err = PSTR()
check("pc_rotate90 0/4 角度报错（仅支持 1..3）",
      B["pc_rotate90"](p0, 0, C.byref(PVOID()), C.byref(err)) == 0 and len(take_err(err)) > 0)
err = PSTR()
check("pc_rotate90 越界角度 4 报错",
      B["pc_rotate90"](p0, 4, C.byref(PVOID()), C.byref(err)) == 0 and len(take_err(err)) > 0)
autoq = PcQuad()
r = B["pc_auto_detect_quad"](p0, C.byref(autoq))
check("pc_auto_detect_quad 调用安全", r in (0, 1), r)

cfg = PcCorrectionSettings()
cfg.mode = 2
cfg.margin_px = 10
cfg.auto_crop = 1
cfg.fill_white = 1
cfg.remove_background = 1
cfg.auto_rotate = 1
cfg.deskew_enabled = 1
for fn, args in [
    ("pc_deskew", (p0, 5.0)),
    ("pc_perspective", (p0, C.byref(q))),
    ("pc_remove_background", (p0, C.byref(q))),
]:
    out = PVOID()
    err = PSTR()
    r = B[fn](*args, C.byref(cfg), C.byref(out), C.byref(err))
    e = take_err(err)
    check(fn, r == 1 and out.value is not None and img_info(out)[0] == 1, e)
    ok_png, p, e2 = export_png(out, fn + ".png")
    check(fn + " 导出 PNG", ok_png and p.exists() and p.stat().st_size > 1000, e2)
    free_img(out)

corr = PVOID()
outq = PcQuad()
angle = C.c_double()
err = PSTR()
r = B["pc_correct_image"](p0, None, C.byref(cfg), C.byref(corr), C.byref(outq), C.byref(angle), C.byref(err))
e = take_err(err)
check("pc_correct_image", r == 1 and corr.value is not None, e)
check("pc_correct_image(NULL 设置) 安全",
      B["pc_correct_image"](p0, None, None, C.byref(PVOID()), C.byref(PcQuad()), C.byref(C.c_double()), C.byref(PSTR())) == 1)
check("pc_correct_image(NULL 图像) 报错",
      B["pc_correct_image"](None, None, None, C.byref(PVOID()), C.byref(PcQuad()), C.byref(C.c_double()), C.byref(PSTR())) == 0)

# ---- 6. 展平 ----
print("\n[6] 纸张展平")
model = PVOID()
err = PSTR()
r = B["pc_dewarp_estimate"](corr, C.byref(model), C.byref(err))
e = take_err(err)
check("pc_dewarp_estimate（无弯曲时正常返回 0 并写原因）", r in (0, 1) and (r == 1 or len(e) > 0), e)
if r == 1:
    dw = PcDewarpSettings(1.0, 0, 8, 1)
    dwout = PVOID()
    err = PSTR()
    r2 = B["pc_dewarp_apply"](corr, model, C.byref(dw), C.byref(dwout), C.byref(err))
    check("pc_dewarp_apply", r2 == 1 and dwout.value is not None, take_err(err))
    free_img(dwout)
    B["pc_dewarp_free"](model)
check("pc_dewarp_apply(NULL 模型) 报错",
      B["pc_dewarp_apply"](corr, None, None, C.byref(PVOID()), C.byref(PSTR())) == 0)
B["pc_dewarp_free"](None)

# ---- 7. 导出与批处理 ----
print("\n[7] 导出 / 批处理")
ok, p, e = export_png(corr, "corrected.png")
check("pc_export_image", ok and p.exists() and Image.open(p).size == (img_info(corr)[1], img_info(corr)[2]), e)
err = PSTR()
r = B["pc_export_image"](corr, to_bytes(OUT / "auto_created" / "x.png"), C.byref(err))
check("pc_export_image 自动创建目录", r == 1 and (OUT / "auto_created" / "x.png").exists(), take_err(err))
err = PSTR()
check("pc_export_image 空路径报错",
      B["pc_export_image"](corr, None, C.byref(err)) == 0 and len(take_err(err)) > 0)

imgs = (PVOID * 2)(p0, corr)
pdf2 = OUT / "export_two.pdf"
err = PSTR()
r = B["pc_export_pdf"](imgs, 2, to_bytes(pdf2), 200.0, C.byref(err))
e = take_err(err)
check("pc_export_pdf 两页", r == 1 and pdf2.exists() and pdf2.read_bytes()[:4] == b"%PDF", e)
err = PSTR()
check("pc_export_pdf 0 页报错", B["pc_export_pdf"](imgs, 0, to_bytes(OUT / "empty.pdf"), 200.0, C.byref(err)) == 0
      and len(take_err(err)) > 0)

cb_calls = []
@CB_PROGRESS
def on_progress(user, idx, total, name):
    cb_calls.append((idx, total, s(name)))

bopt = PcBatchOptions()
bopt.input_path = to_bytes(SAMPLE_PDF)
bopt.output_dir = to_bytes(OUT / "batch")
bopt.file_prefix = b"pg_"
bopt.settings = cfg
bopt.thread_count = 4
bopt.merge_to_pdf = 1
err = PSTR()
t1 = time.perf_counter()
r = B["pc_batch_run"](C.byref(bopt), on_progress, None, C.byref(err))
e = take_err(err)
check("pc_batch_run 4 线程合并 PDF", r == 1 and len(cb_calls) == 3, e)
check("pc_batch_run 进度回调 3 页（多线程顺序不保证）", sorted(c[0] for c in cb_calls) == [1, 2, 3], cb_calls)
batch_pdf = OUT / "batch" / "pg_.pdf"
check("pc_batch_run 输出存在", batch_pdf.exists() and batch_pdf.read_bytes()[:4] == b"%PDF",
      round(time.perf_counter() - t1, 2))
bopt.input_path = to_bytes(OUT / "nonexistent.pdf")
err = PSTR()
check("pc_batch_run 不存在输入报错",
      B["pc_batch_run"](C.byref(bopt), CB_PROGRESS(), None, C.byref(err)) == 0 and len(take_err(err)) > 0)

# ---- 8. OCR 与表格 ----
print("\n[8] OCR / 表格导出")
B["pc_ocr_set_search_dir"](to_bytes(PORTABLE))
exe, td, err = PSTR(), PSTR(), PSTR()
r = B["pc_ocr_find"](C.byref(exe), C.byref(td), C.byref(err))
e = take_err(err)
check("pc_ocr_find 找到内置 Tesseract", r == 1 and "tesseract" in s(exe).lower(), f"{s(exe)} | {s(td)} {e}")
B["pc_free"](exe)
B["pc_free"](td)

ocr_json = PSTR()
err = PSTR()
t1 = time.perf_counter()
r = B["pc_ocr_image"](corr, b"auto", C.byref(ocr_json), C.byref(err))
e = take_err(err)
parsed = {}
if r == 1 and ocr_json.value:
    try:
        parsed = json.loads(s(ocr_json))
    except Exception as ex:
        e = str(ex)
check("pc_ocr_image（内置中文+英文）", r == 1 and parsed.get("ok") is True, f"{e} {round(time.perf_counter()-t1,2)}s")
B["pc_free"](ocr_json)

ana = PSTR()
r = B["pc_ocr_analyze"](b"\xe5\x90\x88\xe5\x90\x8c\xe7\xbc\x96\xe5\x8f\xb7\xef\xbc\x9aHT-2026-001 \xe7\x94\xb2\xe6\x96\xb9\xe5\x90\x88\xe5\x90\x8c", C.byref(ana))
ana_s = s(ana)
check("pc_ocr_analyze 识别合同", r == 1 and "合同" in ana_s, ana_s[:120])
B["pc_free"](ana)

if parsed:
    js = json.dumps(parsed, ensure_ascii=False).encode("utf-8")
    for fmt, ext in ((0, "xlsx"), (1, "docx")):
        target = OUT / f"table.{ext}"
        err = PSTR()
        r = B["pc_table_export"](js, to_bytes(target), to_bytes("测试表格"), fmt, C.byref(err))
        e = take_err(err)
        valid = r == 1 and target.exists() and zipfile.is_zipfile(target)
        check(f"pc_table_export {ext}", valid, e)
err = PSTR()
check("pc_table_export 非法 JSON 报错",
      B["pc_table_export"](b"not json", to_bytes(OUT / "bad.xlsx"), None, 0, C.byref(err)) == 0
      and len(take_err(err)) > 0)

# ---- 9. 归档 ----
print("\n[9] 分类归档")
root = PSTR()
check("pc_archive_default_root", B["pc_archive_default_root"](C.byref(root)) == 1 and len(s(root)) > 0, s(root))
B["pc_free"](root)
arch = OUT / "arch"
js = PSTR()
err = PSTR()
r = B["pc_archive_categories"](to_bytes(arch), C.byref(js), C.byref(err))
cats = json.loads(s(js)) if r == 1 and js.value else []
check("pc_archive_categories 5 个分类", r == 1 and len(cats) == 5 and "合同" in cats, cats)
B["pc_free"](js)

cat = PSTR()
err = PSTR()
r = B["pc_archive_suggest"](to_bytes(arch), to_bytes("2026年销售合同.pdf"), C.byref(cat), C.byref(err))
check("pc_archive_suggest 合同", r == 1 and s(cat) == "合同", f"{s(cat)} {take_err(err)}")
B["pc_free"](cat)

arr = (PVOID * 1)(corr)
addjson = PSTR()
err = PSTR()
r = B["pc_archive_add"](to_bytes(arch), to_bytes("测试合同"), to_bytes("合同"),
                        to_bytes("合同.pdf"), arr, 1, C.byref(addjson), C.byref(err))
e = take_err(err)
entry = json.loads(s(addjson)) if r == 1 and addjson.value else {}
aid = entry.get("id", "")
check("pc_archive_add", r == 1 and aid != "" and entry.get("version") == 1, e)
B["pc_free"](addjson)

js = PSTR()
err = PSTR()
r = B["pc_archive_list"](to_bytes(arch), C.byref(js), C.byref(err))
check("pc_archive_list 包含新增条目", r == 1 and aid in s(js), take_err(err))
B["pc_free"](js)

js = PSTR()
err = PSTR()
r = B["pc_archive_move"](to_bytes(arch), to_bytes(aid), to_bytes("发票"), C.byref(js), C.byref(err))
check("pc_archive_move 改分类", r == 1 and '"category" : "发票"' in s(js) or (r == 1 and "发票" in s(js)), take_err(err))
B["pc_free"](js)

thumb = PVOID()
err = PSTR()
r = B["pc_make_thumbnail"](corr, 160, 160, C.byref(thumb), C.byref(err))
ti = img_info(thumb) if thumb.value else None
check("pc_make_thumbnail 缩放", r == 1 and ti and ti[1] <= 160 and ti[2] <= 160, ti)
free_img(thumb)

err = PSTR()
check("pc_archive_delete 无效 ID 报错",
      B["pc_archive_delete"](to_bytes(arch), b"no_such_id", C.byref(err)) == 0 and len(take_err(err)) > 0)
err = PSTR()
check("pc_archive_delete", B["pc_archive_delete"](to_bytes(arch), to_bytes(aid), C.byref(err)) == 1, take_err(err))

# ---- 10. 印章 ----
print("\n[10] 印章 / 骑缝章")
opts = PcStampOptions()
B["pc_stamp_default_options"](1, C.byref(opts))
check("pc_stamp_default_options", opts.size_mm > 0 and opts.opacity_pct > 0, f"size={opts.size_mm}")

master = PVOID()
err = PSTR()
r = B["pc_stamp_load_master"](to_bytes(test_png), 1, C.byref(master), C.byref(err))
check("pc_stamp_load_master", r == 1 and master.value is not None, take_err(err))
err = PSTR()
check("pc_stamp_load_master 不存在文件报错",
      B["pc_stamp_load_master"](to_bytes(OUT / "no_seal.png"), 1, C.byref(PVOID()), C.byref(err)) == 0
      and len(take_err(err)) > 0)

st = PcStampOptions()
st.page_mode = 0
check("pc_stamp_page_has page_mode=0 全不加", B["pc_stamp_page_has"](0, 3, C.byref(st)) == 0)
st.page_mode = 1
check("pc_stamp_page_has page_mode=1 全加", all(B["pc_stamp_page_has"](i, 3, C.byref(st)) == 1 for i in range(3)))
st.page_mode = 4
check("pc_stamp_page_has page_mode=4 仅首页",
      [B["pc_stamp_page_has"](i, 3, C.byref(st)) for i in range(3)] == [1, 0, 0])
st.page_mode = 5
check("pc_stamp_page_has page_mode=5 仅尾页",
      [B["pc_stamp_page_has"](i, 3, C.byref(st)) for i in range(3)] == [0, 0, 1])
st.page_mode = 6
st.page_range = b"2"
check("pc_stamp_page_has page_mode=6 自定义页 2",
      [B["pc_stamp_page_has"](i, 3, C.byref(st)) for i in range(3)] == [0, 1, 0])

st.page_mode = 0
stout = PVOID()
err = PSTR()
r = B["pc_stamp_render_page"](corr, 0, 3, master, C.byref(st), C.byref(stout), C.byref(err))
check("pc_stamp_render_page 不加章返回空图像", r == 1 and stout.value is None, take_err(err))
st.page_mode = 1
err = PSTR()
r = B["pc_stamp_render_page"](corr, 0, 3, master, C.byref(st), C.byref(stout), C.byref(err))
check("pc_stamp_render_page 盖章输出", r == 1 and stout.value is not None, take_err(err))
free_img(stout)

dated = PVOID()
err = PSTR()
r = B["pc_stamp_compose_date"](master, to_bytes("2027-01-01"), C.byref(dated), C.byref(err))
check("pc_stamp_compose_date", r == 1 and dated.value is not None, take_err(err))
B["pc_stamp_free_master"](dated)
B["pc_stamp_free_master"](master)
B["pc_stamp_free_master"](None)

# ---- 11. 文字批注 / 热敏红章 ----
print("\n[11] 文字批注 / 红章")
m1 = PVOID()
err = PSTR()
r = B["pc_text_mark"](corr, to_bytes("测试批注"), 24, 0, 1, C.byref(m1), C.byref(err))
check("pc_text_mark", r == 1 and m1.value is not None, take_err(err))
free_img(m1)
m1 = PVOID()
err = PSTR()
r = B["pc_text_mark_at"](corr, to_bytes("锚点批注"), 20, 30, 30, 2, C.byref(m1), C.byref(err))
check("pc_text_mark_at", r == 1 and m1.value is not None, take_err(err))
free_img(m1)
m1 = PVOID()
err = PSTR()
r = B["pc_seal_mark"](corr, to_bytes("竹子扫描科技有限公司"), to_bytes("合同专用章"), 15, 4, C.byref(m1), C.byref(err))
check("pc_seal_mark", r == 1 and m1.value is not None, take_err(err))
ok, sp, e = export_png(m1, "seal_mark.png")
im = Image.open(sp).convert("RGB") if ok else None
red = sum(1 for px in (im.get_flattened_data() if hasattr(im, "get_flattened_data") else im.getdata())
          if px[0] > 150 and px[1] < 100) if im else 0
check("pc_seal_mark 输出含红色印章像素", red > 100, red)
free_img(m1)

seal_png = OUT / "text_seal.png"
err = PSTR()
r = B["pc_text_seal_png"](to_bytes("竹子扫描"), to_bytes("财务专用章"), to_bytes(seal_png), C.byref(err))
check("pc_text_seal_png 640x640", r == 1 and seal_png.exists() and Image.open(seal_png).size == (640, 640), take_err(err))

# ---- 12. 发票排版 ----
print("\n[12] 发票排版")
files = (PSTR * 2)(to_bytes(test_png), to_bytes(OUT / "corrected.png"))
for mode, cnt in ((0, 1), (1, 2), (2, 2), (3, 2)):
    pdf = OUT / f"invoice_m{mode}.pdf"
    err = PSTR()
    r = B["pc_invoice_build_pdf"](files, cnt, mode, 2, to_bytes(pdf), C.byref(err))
    check(f"pc_invoice_build_pdf mode={mode}", r == 1 and pdf.exists() and pdf.read_bytes()[:4] == b"%PDF", take_err(err))
badfiles = (PSTR * 1)(to_bytes(OUT / "missing.png"))
err = PSTR()
check("pc_invoice_build_pdf 不存在文件报错",
      B["pc_invoice_build_pdf"](badfiles, 1, 0, 1, to_bytes(OUT / "bad.pdf"), C.byref(err)) == 0
      and len(take_err(err)) > 0)

# ---- 13. 图形标注 ----
print("\n[13] 图形 / 划线标注")
for name, fn, args in [
    ("pc_mark_line 直线", "pc_mark_line", (30, 30, 300, 220, 3, 1, 0)),
    ("pc_mark_line 箭头", "pc_mark_line", (30, 30, 300, 220, 3, 1, 1)),
    ("pc_mark_rect", "pc_mark_rect", (20, 20, 360, 260, 2, 2)),
    ("pc_mark_ellipse", "pc_mark_ellipse", (20, 20, 360, 260, 2, 3)),
]:
    m = PVOID()
    err = PSTR()
    r = B[fn](corr, *args, C.byref(m), C.byref(err))
    e = take_err(err)
    ok, p, e2 = export_png(m, name.split()[0] + (".png" if "直线" not in name else "_line.png"))
    im = Image.open(p).convert("RGB") if ok else None
    colored = sum(1 for px in (im.get_flattened_data() if hasattr(im, "get_flattened_data") else im.getdata())
                  if max(px) - min(px) > 60) if im else 0
    check(name, r == 1 and m.value is not None and colored > 20,
          f"{e} colored_px={colored} {e2}")
    free_img(m)

pts = (PcPoint * 4)(PcPoint(20, 20), PcPoint(120, 100), PcPoint(220, 60), PcPoint(340, 240))
m = PVOID()
err = PSTR()
r = B["pc_mark_freehand"](corr, pts, 4, 3, 4, C.byref(m), C.byref(err))
check("pc_mark_freehand", r == 1 and m.value is not None, take_err(err))
free_img(m)
err = PSTR()
check("pc_mark_freehand 单点报错",
      B["pc_mark_freehand"](corr, pts, 1, 3, 4, C.byref(PVOID()), C.byref(err)) == 0
      and len(take_err(err)) > 0)

# ---- 14. 内置资源 ----
print("\n[14] 内置资源")
qr = PVOID()
err = PSTR()
r = B["pc_sponsor_qr"](C.byref(qr), C.byref(err))
qi = img_info(qr) if qr.value else None
check("pc_sponsor_qr", r == 1 and qi and qi[1] >= 100 and qi[2] >= 100, f"{qi} {take_err(err)}")
free_img(qr)

# ---- 15. 稳定性 / 重复调用 ----
print("\n[15] 稳定性（20 轮图像转换循环）")
stable = True
for i in range(20):
    b = rgb_buffer(32, 24, (i * 10 % 255, 50, 100))
    im_p = PVOID()
    err = PSTR()
    if B["pc_image_from_buffer"](b, 32, 24, 32 * 3, 0, C.byref(im_p), C.byref(err)) != 1:
        stable = False
        take_err(err)
        break
    o_p = PVOID()
    if B["pc_correct_image"](im_p, None, None, C.byref(o_p), C.byref(PcQuad()), C.byref(C.c_double()), C.byref(PSTR())) != 1:
        stable = False
        free_img(im_p)
        break
    free_img(o_p)
    free_img(im_p)
check("20 轮创建/校正/释放无崩溃", stable)

# ---- 16. 布丁式滤镜与去阴影 ----
print("\n[16] 布丁式滤镜与去阴影")

def make_shadow_png():
    """左侧暗阴影、右侧亮纸面的测试图，用于验证去阴影生效"""
    im = Image.new("RGB", (320, 240), (255, 255, 255))
    d = ImageDraw.Draw(im)
    for x in range(0, 120):
        v = 100 + x
        d.line([(x, 0), (x, 240)], fill=(v, v, v))
    d.rectangle([130, 60, 280, 180], fill=(255, 255, 255))
    d.line([(140, 100), (270, 100)], fill=(20, 20, 20), width=3)
    p = OUT / "enhance_input.png"
    im.save(p)
    return p

shadow_png = make_shadow_png()
sh_img, sh_err = PVOID(), PSTR()
check("pc_image_load_file 阴影样本",
      B["pc_image_load_file"](to_bytes(shadow_png), C.byref(sh_img), C.byref(sh_err)) == 1,
      take_err(sh_err))

for strength in (0, 15, 30, 55, 100, 130):
    out, err = PVOID(), PSTR()
    r = B["pc_remove_shadow"](sh_img, strength, C.byref(out), C.byref(err))
    ok, p, e2 = export_png(out, f"remove_shadow_{strength}.png") if r == 1 else (0, None, "")
    im = Image.open(p).convert("L") if ok else None
    px = list(im.getdata()) if im else []
    mean = round(sum(px) / len(px), 1) if px else 0
    check(f"pc_remove_shadow 强度 {strength}", r == 1 and out.value is not None and
          (strength == 0 or mean >= 150), f"mean={mean} {take_err(err)} {e2}")
    free_img(out)

out, err = PVOID(), PSTR()
check("pc_remove_shadow 无效句柄报错",
      B["pc_remove_shadow"](PVOID(), 30, C.byref(out), C.byref(err)) == 0 and len(take_err(err)) > 0)

filter_names = ["原图", "柔和", "增强", "增亮", "灰度", "黑白"]
filter_sigs = {}
for idx, fname in enumerate(filter_names):
    out, err = PVOID(), PSTR()
    r = B["pc_enhance_filter"](sh_img, idx, 0, C.byref(out), C.byref(err))
    ok, p, e2 = export_png(out, f"filter_{idx}.png") if r == 1 else (0, None, "")
    im = Image.open(p).convert("RGB") if ok else None
    px = list(im.getdata()) if im else []
    sig = (sum(a for a, _, _ in px) // len(px), sum(b for _, b, _ in px) // len(px),
           sum(c for _, _, c in px) // len(px)) if px else None
    filter_sigs[idx] = sig
    check(f"pc_enhance_filter {fname}", r == 1 and sig is not None and
          (idx != 5 or (sig[0] == sig[1] == sig[2])),
          f"sig={sig} {take_err(err)} {e2}")
    free_img(out)

check("pc_enhance_filter 黑白与原图不同", filter_sigs[5] != filter_sigs[0], str(filter_sigs))
out, err = PVOID(), PSTR()
check("pc_enhance_filter 滤镜序号越界报错",
      B["pc_enhance_filter"](sh_img, 6, 0, C.byref(out), C.byref(err)) == 0 and len(take_err(err)) > 0)
out, err = PVOID(), PSTR()
check("pc_enhance_filter 滤镜序号负数报错",
      B["pc_enhance_filter"](sh_img, -1, 0, C.byref(out), C.byref(err)) == 0 and len(take_err(err)) > 0)
out, err = PVOID(), PSTR()
r = B["pc_enhance_filter"](sh_img, 0, 55, C.byref(out), C.byref(err))
ok, p, e2 = export_png(out, "filter_original_shadow.png") if r == 1 else (0, None, "")
im = Image.open(p).convert("L") if ok else None
mean = round(sum(list(im.getdata())) / (im.width * im.height), 1) if im else 0
check("pc_enhance_filter 原图+去阴影生效", r == 1 and mean > 170, f"mean={mean} {take_err(err)}")
free_img(out)
free_img(sh_img)

free_img(corr)
free_img(p0)
B["pc_doc_free"](doc)
free_img(img)
B["pc_shutdown"]()

passed = sum(1 for x in RESULTS if x["ok"])
failed = len(RESULTS) - passed
report = {
    "dll": str(DLL_PATH),
    "exported_bound": len(B),
    "total": len(RESULTS),
    "passed": passed,
    "failed": failed,
    "elapsed_sec": round(time.perf_counter() - T0, 2),
    "failures": [x for x in RESULTS if not x["ok"]],
}
(OUT / "ctypes_report.json").write_text(json.dumps(report, ensure_ascii=False, indent=2), encoding="utf-8")
print(f"\n=== 汇总：{passed}/{len(RESULTS)} 通过，{failed} 失败，耗时 {report['elapsed_sec']}s ===")
for x in report["failures"]:
    print("  FAIL:", x["name"], "|", x["detail"])
sys.exit(0 if failed == 0 else 1)
