/**
 * PixelMap 与 RGBA 缓冲、JPEG 文件之间的转换工具。
 */
import { image } from '@kit.ImageKit';
import { fileIo as fs } from '@kit.CoreFileKit';

export interface ImgSize {
  width: number;
  height: number;
}

export interface RgbaImage {
  rgba: Uint8Array;
  width: number;
  height: number;
}

export async function loadPixelMap(path: string): Promise<image.PixelMap> {
  // 相册/相机选择器返回的是媒体库 URI（file://media/...），不是真实文件路径，
  // 必须以只读方式打开成 fd 再解码，否则真机上会失败
  let fd = -1;
  let src: image.ImageSource;
  if (path.startsWith('file://') || path.startsWith('datashare://')) {
    const f = fs.openSync(path, fs.OpenMode.READ_ONLY);
    fd = f.fd;
    src = image.createImageSource(fd);
  } else {
    src = image.createImageSource(path);
  }
  const opts: image.DecodingOptions = { desiredPixelFormat: image.PixelMapFormat.RGBA_8888 };
  const pm = await src.createPixelMap(opts);
  src.release();
  if (fd >= 0) {
    try {
      fs.closeSync(fd);
    } catch (e) {
    }
  }
  return pm;
}

export async function pixelMapToRgba(pm: image.PixelMap): Promise<RgbaImage> {
  const info = await pm.getImageInfo();
  const buf = new ArrayBuffer(info.size.width * info.size.height * 4);
  await pm.readPixelsToBuffer(buf);
  const r: RgbaImage = {
    rgba: new Uint8Array(buf), width: info.size.width, height: info.size.height
  };
  return r;
}

export async function rgbaToPixelMap(rgba: Uint8Array,
  width: number, height: number): Promise<image.PixelMap> {
  const size: image.Size = { width: width, height: height };
  const opts: image.InitializationOptions = {
    size: size, pixelFormat: image.PixelMapFormat.RGBA_8888
  };
  return image.createPixelMap(rgba.buffer, opts);
}

export async function pixelMapToJpegBytes(pm: image.PixelMap, quality: number): Promise<Uint8Array> {
  const packer = image.createImagePacker();
  const opts: image.PackingOption = { format: 'image/jpeg', quality: quality };
  const data = await packer.packToData(pm, opts);
  packer.release();
  return new Uint8Array(data);
}

export async function savePixelMapJpeg(pm: image.PixelMap, path: string,
  quality: number): Promise<void> {
  const bytes = await pixelMapToJpegBytes(pm, quality);
  writeBytes(path, bytes);
}

export function writeBytes(path: string, bytes: Uint8Array): void {
  const f = fs.openSync(path,
    fs.OpenMode.READ_WRITE | fs.OpenMode.CREATE | fs.OpenMode.TRUNC);
  fs.writeSync(f.fd, bytes.buffer);
  fs.closeSync(f.fd);
}

export function readBytes(path: string): Uint8Array {
  const st = fs.statSync(path);
  const buf = new ArrayBuffer(st.size);
  const f = fs.openSync(path, fs.OpenMode.READ_ONLY);
  fs.readSync(f.fd, buf, { offset: 0, length: st.size });
  fs.closeSync(f.fd);
  return new Uint8Array(buf);
}

/** 把相册 URI 导出为应用沙箱内的 JPEG 文件（统一格式、可持久保存），返回尺寸 */
export async function importUriToJpegFile(uri: string, destPath: string): Promise<ImgSize> {
  const pm = await loadPixelMap(uri);
  await savePixelMapJpeg(pm, destPath, 90);
  const info = await pm.getImageInfo();
  const size: ImgSize = { width: info.size.width, height: info.size.height };
  pm.release();
  return size;
}
