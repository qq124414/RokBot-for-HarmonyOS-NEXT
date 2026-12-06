import { fileIo } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';

import { leafName, extensionForMime } from './FileTypes';
export { leafName, extensionForMime } from './FileTypes';

export function tempName(directory: string, name: string, fallbackMime: string = ''): string {
  const rawLeaf = leafName(name);
  const extMatch = /(\.[A-Za-z0-9]{1,10})$/.exec(rawLeaf);
  const ext = extMatch ? extMatch[1].toLowerCase() : extensionForMime(fallbackMime);
  const stemRaw = extMatch ? rawLeaf.slice(0, rawLeaf.length - extMatch[1].length) : rawLeaf;
  const safeStem = stemRaw.replace(/[^\w.\-]/g, '_').replace(/^_+|_+$/g, '').slice(-80) || 'attachment';
  return directory + '/rok-' + util.generateRandomUUID(true) + '-' + safeStem + ext;
}
export function readChunk(fd: number, size: number): ArrayBuffer {
  const buffer = new ArrayBuffer(size);
  const read = fileIo.readSync(fd, buffer);
  if (read === size) return buffer;
  const pieces: Uint8Array = new Uint8Array(size); pieces.set(new Uint8Array(buffer, 0, read));
  let offset = read;
  while (offset < size) {
    const part = new ArrayBuffer(size - offset); const count = fileIo.readSync(fd, part);
    if (count <= 0) throw new Error('File changed during read');
    pieces.set(new Uint8Array(part, 0, count), offset); offset += count;
  }
  return pieces.buffer as ArrayBuffer;
}
export function readFile(path: string, limit: number): ArrayBuffer {
  const file = fileIo.openSync(path, fileIo.OpenMode.READ_ONLY);
  try {
    const size = fileIo.statSync(file.fd).size;
    if (size > limit) throw new Error('File exceeds size limit');
    return size ? readChunk(file.fd, size) : new ArrayBuffer(0);
  } finally { fileIo.closeSync(file); }
}
export function writeChunk(fd: number, bytes: ArrayBuffer): void {
  let offset: number = 0;
  while (offset < bytes.byteLength) {
    const written = fileIo.writeSync(fd, offset ? bytes.slice(offset) : bytes);
    if (written <= 0) throw new Error('Incomplete file write');
    offset += written;
  }
}
export function removeFile(path: string): void { try { fileIo.unlinkSync(path); } catch {} }
export function atomicWrite(path: string, bytes: ArrayBuffer): void {
  const staging = path + '.' + util.generateRandomUUID(true) + '.part';
  const file = fileIo.openSync(staging, fileIo.OpenMode.CREATE | fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.TRUNC | fileIo.OpenMode.NOFOLLOW);
  try {
    try { writeChunk(file.fd, bytes); fileIo.fsyncSync(file.fd); } finally { fileIo.closeSync(file); }
    fileIo.renameSync(staging, path);
  } finally { removeFile(staging); }
}

async function removeStaging(path: string): Promise<void> {
  try { await fileIo.unlink(path); } catch {}
}

export async function atomicWriteAsync(path: string, bytes: ArrayBuffer): Promise<void> {
  if (typeof fileIo.open !== 'function') return atomicWrite(path, bytes);
  const staging = path + '.' + util.generateRandomUUID(true) + '.part';
  const file = await fileIo.open(staging, fileIo.OpenMode.CREATE | fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.TRUNC | fileIo.OpenMode.NOFOLLOW);
  try {
    try {
      let offset = 0;
      while (offset < bytes.byteLength) {
        const written = await fileIo.write(file.fd, offset ? bytes.slice(offset) : bytes);
        if (written <= 0) throw new Error('Incomplete file write');
        offset += written;
      }
      await fileIo.fsync(file.fd);
    } finally { await fileIo.close(file); }
    await fileIo.rename(staging, path);
  } catch (error) {
    await removeStaging(staging);
    throw error as Error;
  }
}
