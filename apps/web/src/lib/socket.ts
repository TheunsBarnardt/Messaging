import { Socket, Channel } from 'phoenix';

import type {
  CallActivePayload,
  CallEndedPayload,
  CallInvitePayload,
  ConversationSummary,
  InboxNew,
  Message,
  MessageSendAck,
  MessageSendRequest,
  ReadCursorRequest,
  SyncInitial,
  SyncSinceRequest,
  SyncSinceResponse,
  Uuid,
} from '@messaging/protocol';

import { WS_URL } from './config';

export type ConnectionState = 'idle' | 'connecting' | 'open' | 'closed';

type AccessTokenProvider = () => string | null | Promise<string | null>;

export interface MessagingSocketOpts {
  url?: string;
  getAccessToken: AccessTokenProvider;
  onConnectionChange?: (state: ConnectionState) => void;
}

/** Web port of the mobile MessagingSocket — same Phoenix-channel surface. */
export class MessagingSocket {
  private readonly url: string;
  private readonly getAccessToken: AccessTokenProvider;
  private readonly onConnectionChange?: (state: ConnectionState) => void;
  private socket: Socket | null = null;

  constructor(opts: MessagingSocketOpts) {
    this.url = opts.url ?? WS_URL;
    this.getAccessToken = opts.getAccessToken;
    this.onConnectionChange = opts.onConnectionChange;
  }

  async connect() {
    if (this.socket && this.socket.isConnected()) return;
    const token = await this.getAccessToken();
    if (!token) throw new Error('cannot connect: no access token');

    this.socket = new Socket(this.url, {
      params: { access_token: token },
      reconnectAfterMs: (tries) => [1000, 2000, 5000, 10000][tries - 1] ?? 10000,
      heartbeatIntervalMs: 30000,
    });

    this.socket.onOpen(() => this.onConnectionChange?.('open'));
    this.socket.onClose(() => this.onConnectionChange?.('closed'));
    this.socket.onError(() => this.onConnectionChange?.('closed'));

    this.onConnectionChange?.('connecting');
    this.socket.connect();
  }

  disconnect() {
    this.socket?.disconnect();
    this.socket = null;
    this.onConnectionChange?.('idle');
  }

  raw(): Socket {
    if (!this.socket) throw new Error('socket not connected');
    return this.socket;
  }

  userChannel(userId: Uuid, handlers: UserChannelHandlers): UserChannelHandle {
    const ch = this.raw().channel(`user:${userId}`, {});
    ch.on('sync:initial', (p: SyncInitial) => handlers.onSyncInitial?.(p));
    ch.on('inbox:new', (p: InboxNew) => handlers.onInboxNew?.(p));
    ch.on('conversation:new', (p: ConversationSummary) => handlers.onConversationNew?.(p));
    ch.on('call:invite', (p: CallInvitePayload) => handlers.onCallInvite?.(p));
    ch.on('call:active', (p: CallActivePayload) => handlers.onCallActive?.(p));
    ch.on('call:ended', (p: CallEndedPayload) => handlers.onCallEnded?.(p));
    return {
      join: () =>
        new Promise((resolve, reject) => {
          ch.join()
            .receive('ok', () => resolve(ch))
            .receive('error', (err: unknown) => reject(err));
        }),
      leave: () => ch.leave(),
      syncSince: (req) =>
        new Promise<SyncSinceResponse>((resolve, reject) => {
          ch.push('sync:since', req)
            .receive('ok', (res: SyncSinceResponse) => resolve(res))
            .receive('error', (err: unknown) => reject(err));
        }),
    };
  }

  conversationChannel(
    conversationId: Uuid,
    handlers: ConversationChannelHandlers,
  ): ConversationChannelHandle {
    const ch = this.raw().channel(`conversation:${conversationId}`, {});
    ch.on('message:new', (p: Message) => handlers.onMessageNew?.(p));
    ch.on('typing:start', (p: { user_id: Uuid }) => handlers.onTyping?.(p, 'start'));
    ch.on('typing:stop', (p: { user_id: Uuid }) => handlers.onTyping?.(p, 'stop'));
    ch.on('read:cursor', (p: { user_id: Uuid; seq: number }) => handlers.onReadCursor?.(p));

    return {
      join: () =>
        new Promise((resolve, reject) => {
          ch.join()
            .receive('ok', () => resolve(ch))
            .receive('error', (err: unknown) => reject(err));
        }),
      leave: () => ch.leave(),
      sendMessage: (req) =>
        new Promise<MessageSendAck>((resolve, reject) => {
          ch.push('message:send', req)
            .receive('ok', (ack: MessageSendAck) => resolve(ack))
            .receive('error', (err: unknown) => reject(err));
        }),
      typing: (kind) => {
        ch.push(`typing:${kind}`, {});
      },
      readCursor: (req) =>
        new Promise<void>((resolve) => {
          ch.push('read:cursor', req).receive('ok', () => resolve());
        }),
    };
  }
}

export interface UserChannelHandlers {
  onSyncInitial?: (p: SyncInitial) => void;
  onInboxNew?: (p: InboxNew) => void;
  onConversationNew?: (p: ConversationSummary) => void;
  onCallInvite?: (p: CallInvitePayload) => void;
  onCallActive?: (p: CallActivePayload) => void;
  onCallEnded?: (p: CallEndedPayload) => void;
}

export interface UserChannelHandle {
  join: () => Promise<Channel>;
  leave: () => void;
  syncSince: (req: SyncSinceRequest) => Promise<SyncSinceResponse>;
}

export interface ConversationChannelHandlers {
  onMessageNew?: (msg: Message) => void;
  onTyping?: (p: { user_id: Uuid }, kind: 'start' | 'stop') => void;
  onReadCursor?: (p: { user_id: Uuid; seq: number }) => void;
}

export interface ConversationChannelHandle {
  join: () => Promise<Channel>;
  leave: () => void;
  sendMessage: (req: MessageSendRequest) => Promise<MessageSendAck>;
  typing: (kind: 'start' | 'stop') => void;
  readCursor: (req: ReadCursorRequest) => Promise<void>;
}
