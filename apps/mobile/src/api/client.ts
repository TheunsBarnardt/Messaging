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

  verifyOtp(phone: string, code: string) {
    return this.request<SessionResponse>('POST', '/api/v1/auth/verify_otp', { phone, code });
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
