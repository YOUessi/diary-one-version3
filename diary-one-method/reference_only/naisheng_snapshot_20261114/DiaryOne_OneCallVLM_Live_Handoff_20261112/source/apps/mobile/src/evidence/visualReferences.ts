/** Shared with the offline builder and cloud reader. A score is NOT a probability. */
export const VISUAL_FEATURES_FILE = 'mobileclip_features.json';
export const VISUAL_FEATURES_SCHEMA = 'DIARY_ONE_MOBILECLIP_FEATURES_V1';
export const REFERENCE_INDEX_SCHEMA = 'DIARY_ONE_VISUAL_REFERENCE_INDEX_V1';
export const MOBILECLIP_SPACE = {
  model_sha256: '7ea0ab32ddbbd1c51b6158f12ccb669968de37125dd7455f04b6e1988cb9a141',
  preprocessing: 'MOBILECLIP_PIL_RGB_SHORT269_CENTER256_V1',
  dimension: 512,
} as const;

export type FeatureRow = {
  asset_id: string; frame_id: string; evidence_sha256: string; input_sha256: string;
  embedding_source: 'DECODED_PROBE' | 'NORMALIZED_PHOTO'; vector: number[];
};
export type ReferenceRow = {
  reference_id: string; entity_id: string; name: string;
  entity_type: 'LANDMARK' | 'ARTWORK' | 'HOME_SCENE' | 'PLACE_SCENE' | 'SPORT_SCENE';
  image_sha256: string; vector: number[];
};
export type ReferenceIndex = {
  schema_version: string; space: typeof MOBILECLIP_SPACE; references: ReferenceRow[];
  sampling_policy?: { enabled: boolean; min_score: number; min_margin: number };
};

export function normalizedFeature(vector: readonly number[]): number[] | null {
  if (vector.length !== 512 || !vector.every(Number.isFinite)) return null;
  const norm = Math.sqrt(vector.reduce((s, v) => s + v * v, 0));
  if (norm < 1e-9) return null;
  return vector.map(v => v / norm);
}

export function featurePacket(manifestSha256: string, rows: FeatureRow[]) {
  return { schema_version: VISUAL_FEATURES_SCHEMA, space: MOBILECLIP_SPACE,
    manifest_sha256: manifestSha256, frames: rows.slice(0, 128) };
}

export function compatibleIndex(index: ReferenceIndex): boolean {
  return index?.schema_version === REFERENCE_INDEX_SCHEMA &&
    index.space?.model_sha256 === MOBILECLIP_SPACE.model_sha256 &&
    index.space?.preprocessing === MOBILECLIP_SPACE.preprocessing && index.space?.dimension === 512 &&
    Array.isArray(index.references) && index.references.length <= 256;
}

export function nearestReference(vector: number[], index: ReferenceIndex) {
  const q = normalizedFeature(vector);
  if (!q || !compatibleIndex(index)) return null;
  const entities = new Map<string, { entity_id: string; score: number }>();
  for (const row of index.references) {
    const r = normalizedFeature(row.vector);
    if (!r) continue;
    const score = q.reduce((s, v, i) => s + v * r[i], 0);
    if (score > (entities.get(row.entity_id)?.score ?? -Infinity)) entities.set(row.entity_id, { entity_id: row.entity_id, score });
  }
  const ranked = [...entities.values()].sort((a, b) => b.score - a.score || a.entity_id.localeCompare(b.entity_id));
  return ranked.length >= 2 ? { ...ranked[0], margin: ranked[0].score - ranked[1].score } : null;
}

/** Optional relevance aid, never a landmark identity assertion. Preserve endpoints,
 * count and FIXED_10; replace at most one interior anchor with a real eligible PTS. */
export function referenceAwareAnchors(points: { actualPtsMs: number; vector: number[] }[],
  baseline: number[], index: ReferenceIndex): number[] {
  const policy = index?.sampling_policy;
  if (!policy?.enabled || !compatibleIndex(index) || baseline.length < 3 || baseline.length >= 10 ||
    !Number.isFinite(policy.min_score) || policy.min_score < 0.5 || policy.min_score > 1 ||
    !Number.isFinite(policy.min_margin) || policy.min_margin < 0.02 || policy.min_margin > 1) return baseline;
  const first = baseline[0], last = baseline[baseline.length - 1];
  const hits = points.map(p => ({ ...p, hit: nearestReference(p.vector, index) }))
    .filter(p => p.hit && p.hit.score >= policy.min_score && p.hit.margin >= policy.min_margin);
  const addition = hits.filter(p => !baseline.includes(p.actualPtsMs) && p.actualPtsMs > first && p.actualPtsMs < last)
    .sort((a, b) => b.hit!.score - a.hit!.score || a.actualPtsMs - b.actualPtsMs)[0];
  if (!addition || hits.some(p => baseline.includes(p.actualPtsMs) && p.hit!.entity_id === addition.hit!.entity_id)) return baseline;
  const donor = baseline.slice(1, -1).sort((a, b) => Math.abs(a - addition.actualPtsMs) - Math.abs(b - addition.actualPtsMs))[0];
  return baseline.map(t => t === donor ? addition.actualPtsMs : t).sort((a, b) => a - b);
}

export function assistWithBundledReferences(points: { actualPtsMs: number; vector: number[] }[], baseline: number[]) {
  if (typeof process === 'undefined' || process.env.EXPO_PUBLIC_REFERENCE_FRAME_ASSIST !== '1') return baseline;
  // Bundled and versioned, no network or remote untrusted sampling instructions.
  const index: ReferenceIndex = require('../../assets/references/mobileclip-index.json');
  return referenceAwareAnchors(points, baseline, index);
}
