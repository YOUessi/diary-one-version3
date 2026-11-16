import { groupMediaByDay } from '../domain/importDays';
import type { PickedMedia } from './types';

// Selection is unlimited. Only each transport/model work unit is bounded.
export const IMPORT_BATCH_MAX_ASSETS = 48;
export const IMPORT_BATCH_MAX_FRAMES = 120;
export const IMPORT_VIDEO_MAX_DURATION_MS = 120_000;

export function estimatedEvidenceFrames(item: PickedMedia): number {
  if (item.mediaType !== 'video') return 1;
  const duration = item.durationMs;
  if (!Number.isFinite(duration) || !duration || duration <= 0 || duration > IMPORT_VIDEO_MAX_DURATION_MS) {
    throw new Error('Video duration must be known and no longer than 120 seconds before queueing.');
  }
  // The v07 router can retain at most ten frames per balanced <=10s window.
  return Math.ceil(duration / 10_000) * 10;
}

export function planImportBatches(items: PickedMedia[]): { dayKey: string; media: PickedMedia[] }[] {
  const result: { dayKey: string; media: PickedMedia[] }[] = [];
  for (const [dayKey, media] of groupMediaByDay(items)) {
    let batch: PickedMedia[] = [];
    let frames = 0;
    for (const item of media) {
      const estimate = estimatedEvidenceFrames(item);
      if (batch.length && (batch.length >= IMPORT_BATCH_MAX_ASSETS || frames + estimate > IMPORT_BATCH_MAX_FRAMES)) {
        result.push({ dayKey, media: batch });
        batch = [];
        frames = 0;
      }
      batch.push(item);
      frames += estimate;
    }
    if (batch.length) result.push({ dayKey, media: batch });
  }
  return result;
}
