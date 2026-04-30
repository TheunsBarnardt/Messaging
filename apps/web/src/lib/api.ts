import type {
  ApiError,
  CreateGroupRequest,
  CreateInviteRequest,
  GroupResponse,
  GroupWithMembersResponse,
  InviteResponse,
  RefreshResponse,
  RequestOtpResponse,
  SessionResponse,
  User,
} from '@messaging/protocol';

import { API_URL } from './config';

/**
 * Web port of the mobile ApiClient. Same shape, fetch-based, no React Native
 * specifics. Token resolution + refresh-on-401 are caller-supplied.
 */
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

export interface ApiClientOpts {
  baseUrl?: string;
  getAccessToken?: AccessTokenProvider;
  refresh?: RefreshFn;
}

export class ApiClient {
  private readonly baseUrl: string;
  private readonly getAccessToken?: AccessTokenProvider;
  private readonly refresh?: RefreshFn;

  constructor(opts: ApiClientOpts = {}) {
    this.baseUrl = (opts.baseUrl ?? API_URL).replace(/\/$/, '');
    this.getAccessToken = opts.getAccessToken;
    this.refresh = opts.refresh;
  }

  // Auth
  requestOtp(phone: string) {
    return this.req<RequestOtpResponse>('POST', '/api/v1/auth/request_otp', { phone });
  }
  verifyOtp(phone: string, code: string, opts: { device_name?: string; platform?: string } = {}) {
    return this.req<SessionResponse>('POST', '/api/v1/auth/verify_otp', {
      phone,
      code,
      ...opts,
    });
  }
  refreshToken(refresh_token: string) {
    return this.req<RefreshResponse>('POST', '/api/v1/auth/refresh', { refresh_token });
  }
  logout(refresh_token: string) {
    return this.req<void>('POST', '/api/v1/auth/logout', { refresh_token });
  }

  // Profile
  me() {
    return this.req<{ user: User }>('GET', '/api/v1/me');
  }
  updateMe(attrs: { display_name?: string; avatar_url?: string }) {
    return this.req<{ user: User }>('PATCH', '/api/v1/me', attrs);
  }

  // Media uploads (Phase 7)
  createUpload(body: import('@messaging/protocol').CreateUploadRequest) {
    return this.req<import('@messaging/protocol').CreateUploadResponse>(
      'POST',
      '/api/v1/media/uploads',
      body,
    );
  }

  completeUpload(id: string, body: import('@messaging/protocol').CompleteUploadRequest = {}) {
    return this.req<import('@messaging/protocol').MediaAssetResponse>(
      'POST',
      `/api/v1/media/uploads/${id}/complete`,
      body,
    );
  }

  mediaDownloadUrl(id: string) {
    return this.req<import('@messaging/protocol').DownloadUrlResponse>(
      'GET',
      `/api/v1/media/${id}/url`,
    );
  }

  // Trust & Safety (Phase 14)
  createReport(body: {
    target: 'conversation' | 'user' | 'message';
    target_conversation_id?: string;
    target_user_id?: string;
    target_message_id?: string;
    reason: string;
    description?: string;
  }) {
    return this.req<{ report: { id: string; status: string } }>('POST', '/api/v1/reports', body);
  }

  blockUser(userId: string, reason?: string) {
    return this.req<void>('POST', '/api/v1/me/blocks', { user_id: userId, reason });
  }

  // Direct conversations
  createDirectConversation(phone: string) {
    return this.req<{
      conversation: import('@messaging/protocol').ConversationSummary;
      other_user: { id: string; phone_e164: string; display_name: string | null };
    }>('POST', '/api/v1/conversations/direct', { phone });
  }

  // Groups (subset — used by web client)
  createGroup(body: CreateGroupRequest) {
    return this.req<GroupResponse>('POST', '/api/v1/groups', body);
  }
  getGroup(id: string) {
    return this.req<GroupWithMembersResponse>('GET', `/api/v1/groups/${id}`);
  }
  createInvite(id: string, body: CreateInviteRequest = {}) {
    return this.req<InviteResponse>('POST', `/api/v1/groups/${id}/invites`, body);
  }
  redeemInvite(token: string) {
    return this.req<GroupResponse>('POST', `/api/v1/invites/${token}/redeem`, {});
  }

  // E2E key endpoints
  uploadIdentityKey(identityPublicKeyBase64: string) {
    return this.req<{
      key: { user_id: string; identity_public_key: string; version: number };
    }>('POST', '/api/v1/me/keys', { identity_public_key: identityPublicKeyBase64 });
  }

  getUserIdentityKey(userId: string) {
    return this.req<{
      key: { user_id: string; identity_public_key: string; version: number };
    }>('GET', `/api/v1/users/${userId}/keys`);
  }

  postWrappedKeys(
    conversationId: string,
    body: {
      key_version?: number;
      entries: { recipient_id: string; wrapped_key: string }[];
    },
  ) {
    return this.req<{ stored: number }>(
      'POST',
      `/api/v1/conversations/${conversationId}/keys`,
      body,
    );
  }

  lookupIdentityKeys(userIds: string[]) {
    return this.req<{ keys: Record<string, string> }>('POST', '/api/v1/users/lookup_keys', {
      user_ids: userIds,
    });
  }

  getMissingKeyRecipients(conversationId: string, keyVersion = 1) {
    return this.req<{ missing: string[]; key_version: number }>(
      'GET',
      `/api/v1/conversations/${conversationId}/keys/missing?key_version=${keyVersion}`,
    );
  }

  getMyWrappedKeys(conversationId: string) {
    return this.req<{
      keys: {
        conversation_id: string;
        recipient_id: string;
        sender_id: string | null;
        key_version: number;
        wrapped_key: string;
      }[];
    }>('GET', `/api/v1/conversations/${conversationId}/keys`);
  }

  // -------------------------------------------------------------------------
  // Linked devices (Phase 12)
  // -------------------------------------------------------------------------

  listDevices() {
    return this.req<{ devices: import('@messaging/protocol').DeviceSummary[] }>(
      'GET',
      '/api/v1/me/devices',
    );
  }

  revokeDevice(id: string) {
    return this.req<void>('DELETE', `/api/v1/me/devices/${id}`);
  }

  createDeviceLink() {
    return this.req<import('@messaging/protocol').DeviceLinkCode>(
      'POST',
      '/api/v1/me/device_links',
    );
  }

  redeemDeviceLink(code: string, opts: { device_name?: string; platform?: string } = {}) {
    return this.req<import('@messaging/protocol').SessionResponse>(
      'POST',
      '/api/v1/auth/redeem_device_link',
      { code, ...opts },
    );
  }

  // -------------------------------------------------------------------------
  // Calls
  // -------------------------------------------------------------------------

  listCalls() {
    return this.req<{ calls: import('@messaging/protocol').Call[] }>('GET', '/api/v1/me/calls');
  }

  startCall(conversationId: string, kind: 'audio' | 'video') {
    return this.req<import('@messaging/protocol').CallSession>(
      'POST',
      `/api/v1/conversations/${conversationId}/calls`,
      { kind },
    );
  }

  joinCall(callId: string) {
    return this.req<import('@messaging/protocol').CallSession>(
      'POST',
      `/api/v1/calls/${callId}/join`,
    );
  }

  declineCall(callId: string) {
    return this.req<{ call: import('@messaging/protocol').Call }>(
      'POST',
      `/api/v1/calls/${callId}/decline`,
    );
  }

  endCall(callId: string) {
    return this.req<{ call: import('@messaging/protocol').Call }>(
      'POST',
      `/api/v1/calls/${callId}/end`,
    );
  }

  // Web Push: same backend route as mobile push, with platform=web
  registerPushDevice(body: {
    platform: 'ios' | 'android' | 'web';
    push_token: string;
    app_version?: string;
    device_model?: string;
  }) {
    return this.req<{ device: { id: string; platform: string; last_seen_at: string } }>(
      'POST',
      '/api/v1/me/push_devices',
      body,
    );
  }

  unregisterPushDevice(token: string) {
    return this.req<void>('DELETE', `/api/v1/me/push_devices/${encodeURIComponent(token)}`);
  }

  // ---------------------------------------------------------------------------
  private async req<T>(
    method: string,
    path: string,
    body?: unknown,
    opts: { isRetry?: boolean } = {},
  ): Promise<T> {
    const headers: Record<string, string> = { Accept: 'application/json' };
    if (body !== undefined) headers['Content-Type'] = 'application/json';

    const token = await this.getAccessToken?.();
    if (token) headers.Authorization = `Bearer ${token}`;

    const res = await fetch(this.baseUrl + path, {
      method,
      headers,
      body: body !== undefined ? JSON.stringify(body) : undefined,
    });

    if (res.status === 401 && !opts.isRetry && this.refresh) {
      const newToken = await this.refresh();
      if (newToken) return this.req<T>(method, path, body, { isRetry: true });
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
