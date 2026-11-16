import * as FileSystem from 'expo-file-system/legacy';

import type { AppLibraryBundle } from '../pipeline/bundleTypes';

import type { ResearchHealth, X02PreviewResult } from './types';

import { useAppStore } from '../store/useAppStore';
import {
  buildAppClientProfile,
  profileHasSignals,
  type AppClientProfileV01,
} from '../domain/memoryPreferencesCloud';
import { ALGORITHM_LOCK } from '../config/algorithmLock';
import { appendRnFile, postMultipartText } from './rnFormData';
import { VISUAL_FEATURES_FILE } from '../evidence/visualReferences';

const DEFAULT_PREVIEW_PATH = ALGORITHM_LOCK.x02PreviewPath;



function base(endpoint: string) {

  return endpoint.trim().replace(/\/+$/, '');

}



function auth(token: string): Record<string, string> {

  const t = token.trim();

  return t ? { Authorization: `Bearer ${t}` } : {};

}



export async function checkResearchHealth(endpoint: string, token: string): Promise<ResearchHealth> {

  const res = await fetch(`${base(endpoint)}/health`, {

    headers: { Accept: 'application/json', ...auth(token) },

  });

  if (!res.ok) {

    throw new Error(`Health check failed (${res.status})`);

  }

  return (await res.json()) as ResearchHealth;

}



export async function resolvePreviewUrl(endpoint: string, token: string): Promise<string> {

  const health = await checkResearchHealth(endpoint, token);

  const path = health.previewPath?.startsWith('/')

    ? health.previewPath

    : DEFAULT_PREVIEW_PATH;

  return `${base(endpoint)}${path}`;

}



type FrameRef = { frame_id: string; relative_path: string };

export async function buildBundleMultipartForm(
  bundleDir: string,
  manifest: AppLibraryBundle,
  clientProfile?: AppClientProfileV01 | { memory_preferences: string[] },
  extraFields?: { day_revision_id?: string },
): Promise<FormData> {
  const form = new FormData();

  if (extraFields?.day_revision_id) {
    form.append('day_revision_id', extraFields.day_revision_id);
  }

  if (clientProfile) {
    const full: AppClientProfileV01 =
      'schema_version' in clientProfile
        ? clientProfile
        : {
            schema_version: 'APP_CLIENT_PROFILE_V01',
            memory_preferences: clientProfile.memory_preferences,
            boost_tags: [],
            avoid_topics: [],
            writing_style: null,
            preferred_categories: [],
          };
    if (profileHasSignals(full)) {
      form.append('app_client_profile', JSON.stringify(full));
    }
  }

  form.append('manifest', JSON.stringify(manifest));
  const featureUri = `${bundleDir}${VISUAL_FEATURES_FILE}`;
  if ((await FileSystem.getInfoAsync(featureUri)).exists) {
    appendRnFile(form, 'mobileclip_features', featureUri, VISUAL_FEATURES_FILE);
  }

  for (const asset of manifest.assets) {
    const frames = (asset.frames as FrameRef[]) ?? [];
    for (const frame of frames) {
      const uri = `${bundleDir}${frame.relative_path}`;
      const name = frame.relative_path.split('/').pop() ?? `${frame.frame_id}.jpg`;
      appendRnFile(form, frame.frame_id, uri, name);
    }
  }

  return form;
}



export async function runResearchPreview(

  endpoint: string,

  token: string,

  bundleDir: string,

  bundleJsonPath: string,

): Promise<X02PreviewResult> {

  const raw = await FileSystem.readAsStringAsync(bundleJsonPath);

  const manifest = JSON.parse(raw) as AppLibraryBundle;

  const profile = buildAppClientProfile(useAppStore.getState().preferences);

  const form = await buildBundleMultipartForm(bundleDir, manifest, profile);



  const previewUrl = await resolvePreviewUrl(endpoint, token);
  const posted = await postMultipartText(previewUrl, form, {
    Accept: 'application/json',
    ...auth(token),
  });

  if (!posted.ok) {
    let detail = `Preview failed (${posted.status})`;
    try {
      const err = JSON.parse(posted.text) as { message?: string; error?: string };
      if (err.message) detail = err.message;
      else if (err.error) detail = err.error;
    } catch {
      if (posted.text) detail = posted.text.slice(0, 300);
    }
    throw new Error(detail);
  }

  return JSON.parse(posted.text) as X02PreviewResult;
}


