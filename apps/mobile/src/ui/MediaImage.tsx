import { useEffect, useState } from 'react';
import { ActivityIndicator, StyleSheet, View, Text } from 'react-native';
import { Image } from 'expo-image';

import { getApiClient } from '../state/auth_store';

interface Props {
  mediaId: string;
  /** If we just uploaded this image and have a local file URI, prefer it. */
  localUri?: string | null;
  width?: number;
  height?: number;
}

const FALLBACK_W = 240;
const FALLBACK_H = 180;

/**
 * Resolves a media id to a presigned URL and renders the image.
 *
 * Caches the URL in component state — does not hit the server again unless
 * the mediaId changes. The presigned URL has its own TTL (1 hour by default);
 * this keeps things simple while we don't have a long-lived chat session.
 */
export default function MediaImage({ mediaId, localUri, width, height }: Props) {
  const [uri, setUri] = useState<string | null>(localUri ?? null);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    if (uri) return;

    let cancelled = false;
    (async () => {
      try {
        const res = await getApiClient().mediaDownloadUrl(mediaId);
        if (!cancelled) setUri(res.url);
      } catch (e) {
        if (!cancelled) setError((e as Error).message);
      }
    })();

    return () => {
      cancelled = true;
    };
  }, [mediaId, uri]);

  const w = width ?? FALLBACK_W;
  const h = height ?? FALLBACK_H;

  if (error) {
    return (
      <View style={[styles.placeholder, { width: w, height: h }]}>
        <Text style={styles.errorText}>Image unavailable</Text>
      </View>
    );
  }

  if (!uri) {
    return (
      <View style={[styles.placeholder, { width: w, height: h }]}>
        <ActivityIndicator />
      </View>
    );
  }

  return (
    <Image
      source={{ uri }}
      style={[styles.image, { width: w, height: h }]}
      contentFit="cover"
      transition={120}
    />
  );
}

const styles = StyleSheet.create({
  image: { borderRadius: 12 },
  placeholder: {
    backgroundColor: '#eee',
    borderRadius: 12,
    alignItems: 'center',
    justifyContent: 'center',
  },
  errorText: { fontSize: 12, color: '#888' },
});
