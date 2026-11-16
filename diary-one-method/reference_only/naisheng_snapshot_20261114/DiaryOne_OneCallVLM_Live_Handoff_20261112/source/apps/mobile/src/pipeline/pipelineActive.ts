import type { PipelineTask } from './types';

export function isPipelineActive(tasks: PipelineTask[]): boolean {
  return tasks.some((t) => t.status !== 'succeeded' && t.status !== 'failed');
}

export function activePipelineTask(tasks: PipelineTask[]): PipelineTask | undefined {
  // Waiting batches must not hide the failed batch that is blocking them.
  return tasks.find((t) => !['queued', 'succeeded', 'failed'].includes(t.status))
    ?? tasks.find((t) => t.status === 'failed' && tasks.some(next =>
      next.status === 'queued' && next.importGroupId && next.importGroupId === t.importGroupId))
    ?? tasks.find((t) => t.status === 'queued')
    ?? (tasks[0]?.status === 'failed' ? tasks[0] : undefined);
}
