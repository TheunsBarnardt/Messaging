import * as FileSystem from 'expo-file-system/legacy';
import * as ImageManipulator from 'expo-image-manipulator';
import * as ImagePicker from 'expo-image-picker';

import type { Uuid } from '@messaging/protocol';

import { getApiClient } from '../state/auth_store';

const MAX_DIM = 1920;
const JPEG_QUALITY = 0.85;

export interface ImageUploadResult {
  mediaId: Uuid;
  width: number;
  height: number;
  byteSize: number;
  localUri: string;
}

/**
 * Pick an image from the library, downscale to <=1920px on the long edge,
 * strip EXIF (manipulator's default), upload via presigned PUT, then mark
 * the asset complete on the server.
 *
 * Returns the resulting `media_id` plus a few hints. Throws on failure.
 */
export async function pickResizeAndUploadImage(opts: {
  conversationId?: Uuid;
}): Promise<ImageUploadResult | null> {
  // Permission flow
  const perm = await ImagePicker.requestMediaLibraryPermissionsAsync();
  if (perm.status !== 'granted') {
    throw new Error('Photo library permission was denied');
  }

  const picked = await ImagePicker.launchImageLibraryAsync({
    mediaTypes: ImagePicker.MediaTypeOptions.Images,
    quality: 1,
    allowsEditing: false,
    exif: false,
  });

  if (picked.canceled || picked.assets.length === 0) return null;

  const asset = picked.assets[0]!;

  // Downscale: figure out the longest edge.
  const longest = Math.max(asset.width ?? 0, asset.height ?? 0);
  const resizeActions: ImageManipulator.Action[] =
    longest > MAX_DIM
      ? [
          {
            resize:
              (asset.width ?? 0) >= (asset.height ?? 0) ? { width: MAX_DIM } : { height: MAX_DIM },
          },
        ]
      : [];

  const manipulated = await ImageManipulator.manipulateAsync(asset.uri, resizeActions, {
    compress: JPEG_QUALITY,
    format: ImageManipulator.SaveFormat.JPEG,
  });

  const info = await FileSystem.getInfoAsync(manipulated.uri);
  if (!info.exists || info.size == null) {
    throw new Error('Could not stat the manipulated image');
  }

  // 1. Ask the server for a presigned URL.
  const upload = await getApiClient().createUpload({
    kind: 'image',
    content_type: 'image/jpeg',
    conversation_id: opts.conversationId,
  });

  // 2. Upload the bytes directly to S3.
  await uploadToS3(manipulated.uri, upload.upload.upload_url, 'image/jpeg', info.size);

  // 3. Mark the asset complete (server HEADs S3 to verify).
  await getApiClient().completeUpload(upload.upload.id, {
    byte_size: info.size,
    width: manipulated.width,
    height: manipulated.height,
  });

  return {
    mediaId: upload.upload.id,
    width: manipulated.width,
    height: manipulated.height,
    byteSize: info.size,
    localUri: manipulated.uri,
  };
}

async function uploadToS3(
  fileUri: string,
  presignedUrl: string,
  contentType: string,
  byteSize: number,
): Promise<void> {
  // RN's fetch can take a `{ uri }` Blob-ish source via FormData, but for a
  // pure body PUT we need to read the file. expo-file-system's
  // uploadAsync streams the file efficiently.
  const result = await FileSystem.uploadAsync(presignedUrl, fileUri, {
    httpMethod: 'PUT',
    uploadType: FileSystem.FileSystemUploadType.BINARY_CONTENT,
    headers: {
      'Content-Type': contentType,
      'Content-Length': String(byteSize),
    },
  });

  if (result.status < 200 || result.status >= 300) {
    throw new Error(`S3 upload failed: HTTP ${result.status}`);
  }
}
