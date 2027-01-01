/*
 * pagecore.h —— PageStraighten 共享核心库 C ABI（实现见 pagecore_api.pas）
 *
 * 构建：lazbuild nativecore\pagecore.lpi  ->  nativecore\lib\x86_64-win64\pagecore.dll
 * 调用约定：所有函数为 cdecl；返回 1 成功 / 0 失败，失败原因写入 AErr（UTF-8，
 * 由库分配，调用方用 pc_free() 释放）。
 * 句柄：PcImage / PcDocument / PcDewarpModel 为不透明指针，必须用对应 *_free 释放；
 * pc_doc_get_page 得到的 PcImage 是借用句柄（不拥有像素），随文档释放失效。
 * 结构体参数一律传指针，NULL 表示使用默认值。
 */
#ifndef PAGECORE_H
#define PAGECORE_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#define PC_IMAGE_FORMAT_RGB24  0  /* R,G,B 每像素 3 字节 */
#define PC_IMAGE_FORMAT_BGRA32 1  /* B,G,R,A 每像素 4 字节 */

typedef struct PcImage       PcImage;
typedef struct PcDocument    PcDocument;
typedef struct PcDewarpModel PcDewarpModel;
typedef struct PcStampMaster PcStampMaster;

typedef struct PcCorrectionSettings {
    int32_t mode;              /* 0=旋转校直 1=透视拉正 2=两者 */
    double  manual_angle;      /* 手动倾斜角（度），0=自动估算 */
    int32_t margin_px;         /* 输出白边像素 */
    int32_t auto_crop;         /* 0/1 矫正后裁掉多余边缘 */
    int32_t target_width;      /* 0=保持原尺寸 */
    int32_t fill_white;        /* 0/1 空白区域填白 */
    int32_t remove_background; /* 0/1 四边去背景 */
    int32_t auto_rotate;       /* 0/1 自动转正 90/180/270 */
    int32_t deskew_enabled;    /* 0/1 是否执行旋转校直 */
} PcCorrectionSettings;

typedef struct PcDewarpSettings {
    double  strength;          /* 0..1，1=完全拉直 */
    int32_t auto_crop;         /* 0/1 */
    int32_t margin_px;
    int32_t fill_white;        /* 0/1 */
} PcDewarpSettings;

/* 页面四角：左上、右上、右下、左下，每点先 x 后 y */
typedef struct PcQuad {
    double pts[8];
} PcQuad;

typedef struct PcBatchOptions {
    const char *input_path;    /* PDF 文件 / 图片文件 / 图片目录 */
    const char *output_dir;    /* 输出目录 */
    const char *file_prefix;   /* 输出文件名前缀，可为 NULL */
    PcCorrectionSettings settings;
    int32_t enable_dewarp;     /* 0/1 */
    int32_t merge_to_pdf;      /* 0/1 合并输出单份 PDF */
    int32_t thread_count;      /* 工作线程数，<=1 为单线程 */
} PcBatchOptions;

/* 进度回调：在 worker 线程直接触发（不做 Synchronize），宿主自行投递到 UI 线程；
 * file_name 只在回调期间有效 */
typedef void (*PcProgressCallback)(void *user, int32_t page_index,
                                   int32_t page_count, const char *file_name);

/* ---- 运行时 ---- */
const char *pc_version(void);
int32_t     pc_init(void);
void        pc_shutdown(void);
void        pc_free(void *p);

/* ---- 图像 ---- */
int32_t pc_image_load_file(const char *path, PcImage **out_img, char **err);
int32_t pc_image_from_buffer(const uint8_t *data, int32_t w, int32_t h,
                             int32_t stride, int32_t format,
                             PcImage **out_img, char **err);
int32_t pc_image_info(PcImage *img, int32_t *w, int32_t *h, int32_t *format);
int32_t pc_image_to_buffer(PcImage *img, uint8_t *buf, int32_t buf_size,
                           int32_t stride, int32_t format);
int32_t pc_image_width(PcImage *img);
int32_t pc_image_height(PcImage *img);
void    pc_image_free(PcImage *img);

/* ---- 文档（PDF / 图片 / 图片目录） ---- */
int32_t  pc_doc_load(const char *path, const char *password, PcDocument **out_doc,
                     int32_t *need_password, char **err);
int32_t  pc_doc_page_count(PcDocument *doc);
int32_t  pc_doc_get_page(PcDocument *doc, int32_t index, PcImage **out_img);
void     pc_doc_free(PcDocument *doc);

/* ---- 几何 ---- */
int32_t pc_default_quad(int32_t width, int32_t height, int32_t margin, PcQuad *out_quad);
double  pc_quad_skew_angle(const PcQuad *quad);

/* ---- 校正 ---- */
int32_t pc_detect_page_turn(PcImage *img, int32_t *quarter_turns);
int32_t pc_estimate_skew(PcImage *img, double *angle_deg);
int32_t pc_rotate90(PcImage *img, int32_t quarter_turns, PcImage **out_img, char **err);
int32_t pc_auto_detect_quad(PcImage *img, PcQuad *out_quad);
int32_t pc_deskew(PcImage *img, double angle_deg, const PcCorrectionSettings *settings,
                  PcImage **out_img, char **err);
int32_t pc_perspective(PcImage *img, const PcQuad *quad,
                       const PcCorrectionSettings *settings,
                       PcImage **out_img, char **err);
int32_t pc_remove_background(PcImage *img, const PcQuad *quad,
                             const PcCorrectionSettings *settings,
                             PcImage **out_img, char **err);
/* 组合校正：自动转正 -> 去背景/透视/旋转校直。quad 为 NULL 时用整幅画布四角 */
int32_t pc_correct_image(PcImage *img, const PcQuad *quad,
                         const PcCorrectionSettings *settings,
                         PcImage **out_img, PcQuad *out_quad, double *out_angle_deg,
                         char **err);

/* ---- 纸张展平 ---- */
int32_t pc_dewarp_estimate(PcImage *img, PcDewarpModel **out_model, char **err);
int32_t pc_dewarp_apply(PcImage *img, PcDewarpModel *model,
                        const PcDewarpSettings *settings, PcImage **out_img, char **err);
void    pc_dewarp_free(PcDewarpModel *model);

/* ---- 导出 / 批处理 ---- */
int32_t pc_export_image(PcImage *img, const char *out_path, char **err);
int32_t pc_export_pdf(PcImage **imgs, int32_t count, const char *out_path,
                      double dpi, char **err);
int32_t pc_batch_run(const PcBatchOptions *options, PcProgressCallback callback,
                     void *user, char **err);

/* ---- OCR / 表格 ----
 * 结果 JSON：{"ok":true,"text":..,"words":[{"text","left","top","width",
 * "height","conf","line"}],"analysis":{"docType","category","contractNo",
 * "title","summary"},"table":{"colCount":n,"rows":[[..],..]}} */
int32_t pc_ocr_find(char **out_exe, char **out_tessdata, char **err);
/* 设置 OCR 引擎查找基准目录（tesseract/tessdata 所在）；NULL 或 "" 恢复默认（宿主程序目录） */
void    pc_ocr_set_search_dir(const char *dir);
/* psm 为 NULL/""/"auto" 时自动在 psm 6 与 psm 3 间择优，否则按指定 psm 执行 */
int32_t pc_ocr_image(PcImage *img, const char *psm, char **out_json, char **err);
/* 仅分析文本：返回 {"docType","category","contractNo","title","summary"} */
int32_t pc_ocr_analyze(const char *text, char **out_json);
/* 导出 OCR 结果 JSON 中的 table：format 0=.xlsx 1=.docx */
int32_t pc_table_export(const char *ocr_json, const char *out_path,
                        const char *title, int32_t format, char **err);

/* ---- 归档 ----
 * 条目 JSON：{"id","title","category","file","thumb","source","pageCount",
 * "version","savedDate","archivedAt"} */
int32_t pc_archive_default_root(char **out_root);
int32_t pc_archive_categories(const char *root, char **out_json, char **err);
int32_t pc_archive_suggest(const char *root, const char *name_or_path,
                           char **out_category, char **err);
int32_t pc_archive_list(const char *root, char **out_json, char **err);
int32_t pc_archive_add(const char *root, const char *title, const char *category,
                       const char *source_name, PcImage **imgs, int32_t count,
                       char **out_json, char **err);
int32_t pc_archive_delete(const char *root, const char *id, char **err);
int32_t pc_archive_move(const char *root, const char *id, const char *new_category,
                        char **out_json, char **err);
int32_t pc_make_thumbnail(PcImage *img, int32_t max_w, int32_t max_h,
                          PcImage **out_img, char **err);

/* ---- 印章 / 骑缝章 / 签字（纯像素叠加） ----
 * page_mode : 0=不加 1=全部页 2=首页不加 3=尾页不加 4=仅首页 5=仅尾页 6=自定义
 * ride_mode : 0=不加 1=全部页 2=奇数页 3=偶数页 4=自定义
 * ride_edge : 0=上 1=下 2=左 3=右
 * sign_date_enabled / sign_date_text 属界面签字日期合成，核心渲染不消费 */
typedef struct PcStampOptions {
    const char *image_path;
    double      size_mm;
    double      rotation_deg;
    int32_t     opacity_pct;
    int32_t     white_transparent;
    int32_t     random_jitter;
    int32_t     page_mode;
    double      center_x;
    double      center_y;
    const char *page_range;
    int32_t     ride_mode;
    int32_t     ride_edge;
    int32_t     ride_pos_pct;
    int32_t     max_splits;
    int32_t     sign_date_enabled;
    const char *sign_date_text;
} PcStampOptions;

void    pc_stamp_default_options(int32_t kind, PcStampOptions *out_opts);
int32_t pc_stamp_load_master(const char *image_path, int32_t white_transparent,
                             PcStampMaster **out_master, char **err);
void    pc_stamp_free_master(PcStampMaster *master);
int32_t pc_stamp_page_has(int32_t page_index, int32_t page_total,
                          const PcStampOptions *opts);
/* 该页无需盖章时返回 1 且 *out_img = NULL；出错返回 0 并写 err */
int32_t pc_stamp_render_page(PcImage *img, int32_t page_index, int32_t page_total,
                             PcStampMaster *master, const PcStampOptions *opts,
                             PcImage **out_img, char **err);

/* ---- 批注 / 文字印章 / 签字日期 ---- */
/* 是否支持核心文字渲染（当前 Windows 为 1，其他平台为 0） */
int32_t pc_text_render_available(void);
/* 文字批注：pos_idx 0=右下 1=左下 2=右上 3=左上 4=居中，
 * color_idx 0=黑 1=红 2=蓝 3=绿 4=橙；成功返回新图像句柄 */
int32_t pc_text_mark(PcImage *img, const char *text, int32_t font_size,
                     int32_t pos_idx, int32_t color_idx,
                     PcImage **out_img, char **err);
/* 文字批注：以 (anchor_x, anchor_y) 为文字块左上角 */
int32_t pc_text_mark_at(PcImage *img, const char *text, int32_t font_size,
                        int32_t anchor_x, int32_t anchor_y, int32_t color_idx,
                        PcImage **out_img, char **err);
/* 热敏红章（双圆环 + 五角星 + 单位名称 + 印章文字）：
 * radius_pct 5..35，pos_idx 0=右下 1=左下 2=右上 3=左上 4=居中 */
int32_t pc_seal_mark(PcImage *img, const char *org_name, const char *seal_text,
                     int32_t radius_pct, int32_t pos_idx,
                     PcImage **out_img, char **err);
/* 生成一枚只含红章的白底 PNG（640x640） */
int32_t pc_text_seal_png(const char *org_name, const char *seal_text,
                         const char *out_file, char **err);
/* 在签字母版下方合成日期文字（颜色取自笔迹），输出新母版句柄，
 * 用 pc_stamp_free_master 释放 */
int32_t pc_stamp_compose_date(PcStampMaster *master, const char *date_text,
                              PcStampMaster **out_master, char **err);

/* ---- 发票排版 ---- */
/* 把 files 中的发票/票据文件合成为 A4 PDF。
 * mode: 0=单张 1=重复两张 2=两张拼版 3=自动多格（每页 per_page 张，1..9） */
int32_t pc_invoice_build_pdf(const char *const *files, int32_t file_count,
                             int32_t mode, int32_t per_page,
                             const char *out_pdf, char **err);

/* ---- 图形 / 划线标注 ---- */
typedef struct PcPoint {
    int32_t x, y;
} PcPoint;

/* color_idx: 0=黑 1=红 2=蓝 3=绿 4=橙；坐标为页面像素 */
/* 直线（arrow != 0 时带箭头），line_width >= 1 */
int32_t pc_mark_line(PcImage *img, int32_t x1, int32_t y1, int32_t x2, int32_t y2,
                     int32_t line_width, int32_t color_idx, int32_t arrow,
                     PcImage **out_img, char **err);
/* 矩形边框（左上/右下坐标） */
int32_t pc_mark_rect(PcImage *img, int32_t x1, int32_t y1, int32_t x2, int32_t y2,
                     int32_t line_width, int32_t color_idx,
                     PcImage **out_img, char **err);
/* 椭圆边框（外接框左上/右下坐标） */
int32_t pc_mark_ellipse(PcImage *img, int32_t x1, int32_t y1, int32_t x2, int32_t y2,
                        int32_t line_width, int32_t color_idx,
                        PcImage **out_img, char **err);
/* 自由线（折线，至少 2 个点） */
int32_t pc_mark_freehand(PcImage *img, const PcPoint *points, int32_t point_count,
                         int32_t line_width, int32_t color_idx,
                         PcImage **out_img, char **err);

/* ---- 内置资源 ---- */
/* 赞助二维码图像（优先程序目录 sponsor_qr.png/jpg，否则使用内置二维码） */
int32_t pc_sponsor_qr(PcImage **out_img, char **err);

/* ---- 图像增强（布丁式命名滤镜与按需去阴影） ---- */
#define PC_ENHANCE_ORIGINAL  0  /* 原图 */
#define PC_ENHANCE_SOFT      1  /* 柔和 */
#define PC_ENHANCE_ENHANCED  2  /* 增强 */
#define PC_ENHANCE_BRIGHTEN  3  /* 增亮 */
#define PC_ENHANCE_GRAY      4  /* 灰度 */
#define PC_ENHANCE_MONO      5  /* 黑白（Sauvola 自适应二值化） */

/* 去阴影：strength 0..100，背景估计 + 除法归一化 + 中值滤波 */
int32_t pc_remove_shadow(PcImage *img, int32_t strength,
                         PcImage **out_img, char **err);
/* 命名滤镜：shadow_strength > 0 时先执行去阴影（推荐增强 55、柔和 25） */
int32_t pc_enhance_filter(PcImage *img, int32_t filter, int32_t shadow_strength,
                          PcImage **out_img, char **err);

#ifdef __cplusplus
}
#endif

#endif /* PAGECORE_H */
