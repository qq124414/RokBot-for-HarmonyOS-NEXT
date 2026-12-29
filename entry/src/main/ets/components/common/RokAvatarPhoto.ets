import { util } from '@kit.ArkTS';
import { fileIo } from '@kit.CoreFileKit';
import { image } from '@kit.ImageKit';
import { photoAccessHelper } from '@kit.MediaLibraryKit';

/**
 * Lets the user pick one photo in the system picker and returns it as a 512px WebP data URL,
 * or '' when the picker was cancelled or the photo could not be read.
 */
export async function pickAvatarDataUrl(): Promise<string> {
  try {
    const options = new photoAccessHelper.PhotoSelectOptions();
    options.MIMEType = photoAccessHelper.PhotoViewMIMETypes.IMAGE_TYPE;
    options.maxSelectNumber = 1;
    const picked = await new photoAccessHelper.PhotoViewPicker().select(options);
    if (picked.photoUris.length === 0) {
      return '';
    }
    const file: fileIo.File = await fileIo.open(picked.photoUris[0], fileIo.OpenMode.READ_ONLY);
    let source: image.ImageSource | null = null;
    let pixels: image.PixelMap | null = null;
    let packer: image.ImagePacker | null = null;
    try {
      source = image.createImageSource(file.fd);
      pixels = await source.createPixelMap({ desiredSize: { width: 512, height: 512 } });
      packer = image.createImagePacker();
      const packed = await packer.packToData(pixels, { format: 'image/webp', quality: 86 });
      return packed.byteLength > 0
        ? 'data:image/webp;base64,' + await new util.Base64Helper().encodeToString(new Uint8Array(packed))
        : '';
    } finally {
      try { await pixels?.release(); } catch {}
      try { await packer?.release(); } catch {}
      try { await source?.release(); } catch {}
      await fileIo.close(file);
    }
  } catch {
    return '';
  }
}
