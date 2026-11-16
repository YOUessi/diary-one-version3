import * as FileSystem from 'expo-file-system/legacy';
import { ensureLocalFileUri } from './ensureLocalFileUri';
import type { PickedMedia } from './types';

/** Copy picker cache files before processing any batch, so later batches survive a restart. */
export async function retainQueuedSources(
  taskId: string,
  media: PickedMedia[],
  assertCurrent: () => void,
  onRetained: (media: PickedMedia[]) => void,
): Promise<void> {
  if (!/^[\w-]+$/.test(taskId)) throw new Error('Invalid import task identity');
  const root = FileSystem.documentDirectory;
  if (!root) throw new Error('documentDirectory unavailable');
  const folder = `${root}bundles/bundle-${taskId}/pending/`;
  await FileSystem.makeDirectoryAsync(folder, { intermediates: true });
  const retained = [...media];
  for (let index = 0; index < media.length; index++) {
    assertCurrent();
    const item = media[index];
    if (item.uri.startsWith(folder) && (await FileSystem.getInfoAsync(item.uri)).exists) continue;
    const source = await ensureLocalFileUri(item.uri, `pending-${taskId}-${index}`);
    assertCurrent();
    const extension = item.fileName?.match(/\.([a-zA-Z0-9]{1,10})$/)?.[1]
      ?? (item.mediaType === 'video' ? 'mp4' : 'jpg');
    const target = `${folder}${index}.${extension.toLowerCase()}`;
    await FileSystem.copyAsync({ from: source, to: target });
    try { assertCurrent(); } catch (error) {
      // Account cleanup may have run while the native copy was completing.
      await FileSystem.deleteAsync(target, { idempotent: true }).catch(() => {});
      throw error;
    }
    retained[index] = { ...item, uri: target };
    onRetained([...retained]);
  }
}
