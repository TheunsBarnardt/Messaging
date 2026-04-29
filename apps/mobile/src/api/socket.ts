import { Socket, Channel } from 'phoenix';

import type {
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

import { WS_URL } from '../config';

type AccessTokenProvider = () => string | null | Promise<string | null>;

export type ConnectionState = 'idle' | 'connecting' | 'open' | 'closed';

export interface MessagingSocketOpts {
  url?: string;
  getAccessToken: AccessTokenProvider;
  onConnectionChange?: (state: ConnectionState) => void;
}

/**
 * Wraps `phoenix.Socket`, hiding token resolution and reconnect details.
 *
 * Usage:
 *
 *     const sock = new MessagingSocket({ getAccessToken: () => store.access });
 *     await sock.connect();
 *     const user = sock.userChannel(currentUserId, { onSyncInitial, onInboxNew });
 *     await user.join();
 */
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

  async connect(): Promise<void> {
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

  // -------------------------------------------------------------------------
  // User channel: per-user inbox
  // -------------------------------------------------------------------------

  userChannel(userId: Uuid, handlers: UserChannelHandlers): UserChannelHandle {
    const ch = this.raw().channel(`user:${userId}`, {});

    ch.on('sync:initial', (payload: SyncInitial) => handlers.onSyncInitial?.(payload));
    ch.on('inbox:new', (payload: InboxNew) => handlers.onInboxNew?.(payload));

    return {
      join: () =>
        new Promise((resolve, reject) => {
          ch.join()
            .receive('ok', () => resolve(ch))
            .receive('error', (err: unknown) => reject(err));
        }),
      leave: () => {
        ch.leave();
      },
      syncSince: (req: SyncSinceRequest) =>
        new Promise<SyncSinceResponse>((resolve, reject) => {
          ch.push('sync:since', req)
            .receive('ok', (res: SyncSinceResponse) => resolve(res))
            .receive('error', (err: unknown) => reject(err));
        }),
    };
  }

  // -------------------------------------------------------------------------
  // Conversation channel
  // -------------------------------------------------------------------------

  conversationChannel(
    conversationId: Uuid,
    handlers: ConversationChannelHandlers,
  ): ConversationChannelHandle {
    const ch = this.raw().channel(`conversation:${conversationId}`, {});

    ch.on('message:new', (payload: Message) => handlers.onMessageNew?.(payload));
    ch.on('typing:start', (p: { user_id: Uuid }) => handlers.onTyping?.(p, 'start'));
    ch.on('typing:stop', (p: { user_id: Uuid }) => handlers.onTyping?.(p, 'stop'));
    ch.on('read:cursor', (p: { user_id: Uuid; seq: number }) => handlers.onReadCursor?.(p));
    ch.on('member:added', (p) => handlers.onMember?.(p, 'added'));
    ch.on('member:removed', (p) => handlers.onMember?.(p, 'removed'));
    ch.on('member:left', (p) => handlers.onMember?.(p, 'left'));

    return {
      join: () =>
        new Promise((resolve, reject) => {
          ch.join()
            .receive('ok', () => resolve(ch))
            .receive('error', (err: unknown) => reject(err));
        }),
      leave: () => {
        ch.leave();
      },
      sendMessage: (req: MessageSendRequest) =>
        new Promise<MessageSendAck>((resolve, reject) => {
          ch.push('message:send', req)
            .receive('ok', (ack: MessageSendAck) => resolve(ack))
            .receive('error', (err: unknown) => reject(err));
        }),
      typing: (kind: 'start' | 'stop') => {
        ch.push(`typing:${kind}`, {});
      },
      readCursor: (req: ReadCursorRequest) =>
        new Promise<void>((resolve) => {
          ch.push('read:cursor', req).receive('ok', () => resolve());
        }),
    };
  }
}

// ---------------------------------------------------------------------------
// Types
// ---------------------------------------------------------------------------

export interface UserChannelHandlers {
  onSyncInitial?: (payload: SyncInitial) => void;
  onInboxNew?: (payload: InboxNew) => void;
}

export interface UserChannelHandle {
  join: () => Promise<Channel>;
  leave: () => void;
  syncSince: (req: SyncSinceRequest) => Promise<SyncSinceResponse>;
}

export interface ConversationChannelHandlers {
  onMessageNew?: (msg: Message) => void;
  onTyping?: (payload: { user_id: Uuid }, kind: 'start' | 'stop') => void;
  onReadCursor?: (payload: { user_id: Uuid; seq: number }) => void;
  onMember?: (payload: unknown, kind: 'added' | 'removed' | 'left') => void;
}

export interface ConversationChannelHandle {
  join: () => Promise<Channel>;
  leave: () => void;
  sendMessage: (req: MessageSendRequest) => Promise<MessageSendAck>;
  typing: (kind: 'start' | 'stop') => void;
  readCursor: (req: ReadCursorRequest) => Promise<void>;
}
