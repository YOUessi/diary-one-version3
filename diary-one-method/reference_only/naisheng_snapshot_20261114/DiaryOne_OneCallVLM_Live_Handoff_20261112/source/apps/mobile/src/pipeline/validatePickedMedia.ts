/**
 * Intake validation before dedupe / Evidence normalize.
 * Fail closed on unsupported or empty assets (Expo Go picker quirks).
 */
import type { PickedMedia } from './types';

const MAX_PHOTO_BYTES = 40 * 1024 * 1024;
const MAX_VIDEO_BYTES = 200 * 1024 * 1024;
// Keep intake consistent with the actual v07 phone decoder/router capability.
const MAX_VIDEO_DURATION_MS = 120_000;

export type MediaValidationResult =
  | { ok: true; items: PickedMedia[] }
  | { ok: false; reason: string; reasonZh: string };

export function validatePickedMedia(items: PickedMedia[]): MediaValidationResult {
  if (!items.length) {
    return { ok: false, reason: 'No media selected.', reasonZh: '没有选中素材，请重新选择。' };
  }

  const accepted: PickedMedia[] = [];
  for (const item of items) {
    if (!item.uri || item.uri.trim() === '') {
      continue;
    }
    if (item.mediaType === 'unknown') {
      continue;
    }
    if (item.mediaType === 'image') {
      if (item.fileSize != null && item.fileSize > MAX_PHOTO_BYTES) {
        return { ok: false, reason: 'A photo is too large (max 40 MB).', reasonZh: '有照片超过 40 MB，请缩小后重新导入。' };
      }
      if (item.width != null && item.height != null && (item.width < 32 || item.height < 32)) {
        continue;
      }
      accepted.push(item);
      continue;
    }
    if (item.mediaType === 'video') {
      if (item.fileSize != null && item.fileSize > MAX_VIDEO_BYTES) {
        return { ok: false, reason: 'A video is too large (max 200 MB).', reasonZh: '有视频超过 200 MB，请压缩或截短后重新导入。' };
      }
      if (item.durationMs == null || !Number.isFinite(item.durationMs) || item.durationMs <= 0) {
        return { ok: false, reason: 'Video duration could not be read.', reasonZh: '有视频无法读取时长，请从相册重新选择可播放的原视频。' };
      }
      if (item.durationMs > MAX_VIDEO_DURATION_MS) {
        return { ok: false, reason: 'A video is longer than 120 seconds.', reasonZh: '当前视频处理支持单段最长 120 秒，请先将长视频分段后导入。' };
      }
      accepted.push(item);
    }
  }

  if (!accepted.length) {
    return { ok: false, reason: 'No valid photos or videos after validation.', reasonZh: '所选素材无法识别为有效照片或视频，请重新选择。' };
  }
  return { ok: true, items: accepted };
}
