import type {
  ApiError,
  CompleteUploadRequest,
  CreateGroupRequest,
  CreateInviteRequest,
  CreateUploadRequest,
  CreateUploadResponse,
  DownloadUrlResponse,
  GroupResponse,
  GroupWithMembersResponse,
  InviteResponse,
  MediaAssetResponse,
  RefreshResponse,
  RequestOtpResponse,
  SessionResponse,
  User,
} from '@messaging/protocol';

import { API_URL } from '../config';

/** Network errors thrown by ApiClient. */
export class ApiClientError extends Error {
  status: number;
  body: ApiError | null;
  constructor(status: number, body: ApiError | null, message?: string) {
    super(message ?? body?.error?.message ?? `HTTP ${status}`);
    this.status = status;
    this.body = body;
  }
}

type AccessTokenProvider = () => string | null | Promise<string | null>;
type RefreshFn = () => Promise<string | null>;

interface ClientOpts {
  baseUrl?: string;
  getAccessToken?: AccessTokenProvider;
  /** Called once on 401 to obtain a new access token; if it returns null, the call fails. */
  refresh?: RefreshFn;
}

/**
 * Thin wrapper around `fetch` for the messaging REST API.
 *
 * - Adds `Authorization: Bearer <access_token>` when `getAccessToken` is set.
 * - On 401, calls `refresh()` exactly once and retries with the new token.
 * - Parses JSON responses; throws `ApiClientError` for 4xx/5xx.
 */
export class ApiClient {
  private readonly baseUrl: string;
  private readonly getAccessToken: AccessTokenProvider | undefined;
  private readonly refresh: RefreshFn | undefined;

  constructor(opts: ClientOpts = {}) {
    this.baseUrl = (opts.baseUrl ?? API_URL).replace(/\/$/, '');
    this.getAccessToken = opts.getAccessToken;
    this.refresh = opts.refresh;
  }

  // -------------------------------------------------------------------------
  // Auth
  // -------------------------------------------------------------------------

  requestOtp(phone: string) {
    return this.request<RequestOtpResponse>('POST', '/api/v1/auth/request_otp', { phone });
  }

  verifyOtp(phone: string, code: string, opts: { device_name?: string; platform?: string } = {}) {
    return this.request<SessionResponse>('POST', '/api/v1/auth/verify_otp', {
      phone,
      code,
      ...opts,
    });
  }

  redeemDeviceLink(code: string, opts: { device_name?: string; platform?: string } = {}) {
    return this.request<SessionResponse>('POST', '/api/v1/auth/redeem_device_link', {
      code,
      ...opts,
    });
  }

  refreshToken(refresh_token: string) {
    return this.request<RefreshResponse>('POST', '/api/v1/auth/refresh', { refresh_token });
  }

  logout(refresh_token: string) {
    return this.request<void>('POST', '/api/v1/auth/logout', { refresh_token });
  }

  // -------------------------------------------------------------------------
  // Profile
  // -------------------------------------------------------------------------

  me() {
    return this.request<{ user: User }>('GET', '/api/v1/me');
  }

  updateMe(attrs: { display_name?: string; avatar_url?: string }) {
    return this.request<{ user: User }>('PATCH', '/api/v1/me', attrs);
  }

  // -------------------------------------------------------------------------
  // Groups
  // -------------------------------------------------------------------------

  createGroup(body: CreateGroupRequest) {
    return this.request<GroupResponse>('POST', '/api/v1/groups', body);
  }

  getGroup(id: string) {
    return this.request<GroupWithMembersResponse>('GET', `/api/v1/groups/${id}`);
  }

  updateGroup(id: string, body: { name?: string; avatar_url?: string; settings?: object }) {
    return this.request<GroupResponse>('PATCH', `/api/v1/groups/${id}`, body);
  }

  addGroupMember(id: string, userId: string) {
    return this.request<void>('POST', `/api/v1/groups/${id}/members`, { user_id: userId });
  }

  removeGroupMember(id: string, userId: string) {
    return this.request<void>('DELETE', `/api/v1/groups/${id}/members/${userId}`);
  }

  changeGroupRole(id: string, userId: string, role: 'owner' | 'admin' | 'member') {
    return this.request<void>('PATCH', `/api/v1/groups/${id}/members/${userId}`, { role });
  }

  createInvite(id: string, body: CreateInviteRequest = {}) {
    return this.request<InviteResponse>('POST', `/api/v1/groups/${id}/invites`, body);
  }

  redeemInvite(token: string) {
    return this.request<GroupResponse>('POST', `/api/v1/invites/${token}/redeem`, {});
  }

  // -------------------------------------------------------------------------
  // Media
  // -------------------------------------------------------------------------

  createUpload(body: CreateUploadRequest) {
    return this.request<CreateUploadResponse>('POST', '/api/v1/media/uploads', body);
  }

  completeUpload(id: string, body: CompleteUploadRequest = {}) {
    return this.request<MediaAssetResponse>('POST', `/api/v1/media/uploads/${id}/complete`, body);
  }

  mediaDownloadUrl(id: string) {
    return this.request<DownloadUrlResponse>('GET', `/api/v1/media/${id}/url`);
  }

  // -------------------------------------------------------------------------
  // E2E identity & conversation keys
  // -------------------------------------------------------------------------

  uploadIdentityKey(identityPublicKeyBase64: string) {
    return this.request<{
      key: { user_id: string; identity_public_key: string; version: number };
    }>('POST', '/api/v1/me/keys', { identity_public_key: identityPublicKeyBase64 });
  }

  getUserIdentityKey(userId: string) {
    return this.request<{
      key: { user_id: string; identity_public_key: string; version: number };
    }>('GET', `/api/v1/users/${userId}/keys`);
  }

  lookupIdentityKeys(userIds: string[]) {
    return this.request<{ keys: Record<string, string> }>('POST', '/api/v1/users/lookup_keys', {
      user_ids: userIds,
    });
  }

  postWrappedKeys(
    conversationId: string,
    body: {
      key_version?: number;
      entries: { recipient_id: string; wrapped_key: string }[];
    },
  ) {
    return this.request<{ stored: number }>(
      'POST',
      `/api/v1/conversations/${conversationId}/keys`,
      body,
    );
  }

  getMyWrappedKeys(conversationId: string) {
    return this.request<{
      keys: {
        conversation_id: string;
        recipient_id: string;
        sender_id: string | null;
        key_version: number;
        wrapped_key: string;
      }[];
    }>('GET', `/api/v1/conversations/${conversationId}/keys`);
  }

  getMissingKeyRecipients(conversationId: string, keyVersion = 1) {
    return this.request<{ missing: string[]; key_version: number }>(
      'GET',
      `/api/v1/conversations/${conversationId}/keys/missing?key_version=${keyVersion}`,
    );
  }

  // -------------------------------------------------------------------------
  // Linked devices (Phase 12)
  // -------------------------------------------------------------------------

  listDevices() {
    return this.request<{ devices: import('@messaging/protocol').DeviceSummary[] }>(
      'GET',
      '/api/v1/me/devices',
    );
  }

  revokeDevice(id: string) {
    return this.request<void>('DELETE', `/api/v1/me/devices/${id}`);
  }

  createDeviceLink() {
    return this.request<import('@messaging/protocol').DeviceLinkCode>(
      'POST',
      '/api/v1/me/device_links',
    );
  }

  // -------------------------------------------------------------------------
  // Calls (Phase 11)
  //
  // The native LiveKit React Native SDK (@livekit/react-native) is not
  // installed yet — it requires a fresh expo prebuild + Android NDK rebuild.
  // The signaling endpoints are wired up so a future commit can drop in the
  // SDK without a server-side change. See PHASE_11_SUMMARY.md.
  // -------------------------------------------------------------------------

  startCall(conversationId: string, kind: 'audio' | 'video') {
    return this.request<import('@messaging/protocol').CallSession>(
      'POST',
      `/api/v1/conversations/${conversationId}/calls`,
      { kind },
    );
  }

  joinCall(callId: string) {
    return this.request<import('@messaging/protocol').CallSession>(
      'POST',
      `/api/v1/calls/${callId}/join`,
    );
  }

  declineCall(callId: string) {
    return this.request<{ call: import('@messaging/protocol').Call }>(
      'POST',
      `/api/v1/calls/${callId}/decline`,
    );
  }

  endCall(callId: string) {
    return this.request<{ call: import('@messaging/protocol').Call }>(
      'POST',
      `/api/v1/calls/${callId}/end`,
    );
  }

  // -------------------------------------------------------------------------
  // Push notifications
  // -------------------------------------------------------------------------

  registerPushDevice(body: {
    platform: 'ios' | 'android' | 'web';
    push_token: string;
    app_version?: string;
    device_model?: string;
  }) {
    return this.request<{ device: { id: string; platform: string; last_seen_at: string } }>(
      'POST',
      '/api/v1/me/push_devices',
      body,
    );
  }

  unregisterPushDevice(token: string) {
    return this.request<void>('DELETE', `/api/v1/me/push_devices/${token}`);
  }

  // -------------------------------------------------------------------------
  // Internals
  // -------------------------------------------------------------------------

  private async request<T>(
    method: string,
    path: string,
    body?: unknown,
    opts: { isRetry?: boolean } = {},
  ): Promise<T> {
    const headers: Record<string, string> = { Accept: 'application/json' };

    if (body !== undefined) {
      headers['Content-Type'] = 'application/json';
    }

    const token = await this.getAccessToken?.();
    if (token) headers.Authorization = `Bearer ${token}`;

    const res = await fetch(this.baseUrl + path, {
      method,
      headers,
      body: body !== undefined ? JSON.stringify(body) : undefined,
    });

    if (res.status === 401 && !opts.isRetry && this.refresh) {
      const newToken = await this.refresh();
      if (newToken) {
        return this.request<T>(method, path, body, { isRetry: true });
      }
    }

    if (res.status === 204) return undefined as T;

    const text = await res.text();
    let parsed: unknown = undefined;
    try {
      parsed = text ? JSON.parse(text) : undefined;
    } catch {
      // ignore
    }

    if (!res.ok) {
      throw new ApiClientError(res.status, (parsed as ApiError) ?? null);
    }

    return parsed as T;
  }
}
