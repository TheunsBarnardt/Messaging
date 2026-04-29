'use client';

import { useEffect, useRef, useState } from 'react';
import {
  Room,
  RoomEvent,
  Track,
  type RemoteTrack,
  type RemoteTrackPublication,
  type RemoteParticipant,
} from 'livekit-client';

import type { CallSession } from '@messaging/protocol';

import { useCallsStore } from '@/lib/calls_store';

interface Props {
  session: CallSession;
  outbound: boolean;
}

/**
 * Mounts a livekit Room. Publishes mic (and camera, if `kind === 'video'`),
 * subscribes to remote tracks, attaches them to <video> / <audio> elements.
 *
 * Limitations (logged in PHASE_11_SUMMARY):
 *   - No frame-level E2E (insertable streams) — relies on TLS + room ACL.
 *   - 1:1 layout only; group layout (up to 8) is not implemented yet.
 *   - No screen-share, no DTMF, no recording.
 */
export default function CallScreen({ session, outbound }: Props) {
  const localVideoRef = useRef<HTMLVideoElement | null>(null);
  const remoteVideoRef = useRef<HTMLVideoElement | null>(null);
  const remoteAudioRef = useRef<HTMLAudioElement | null>(null);
  const roomRef = useRef<Room | null>(null);

  const [muted, setMuted] = useState(false);
  const [cameraOff, setCameraOff] = useState(false);
  const [status, setStatus] = useState(outbound ? 'Calling…' : 'Connecting…');
  const [error, setError] = useState<string | null>(null);

  const endActive = useCallsStore((s) => s.endActive);
  const wantVideo = session.call.kind === 'video';

  useEffect(() => {
    let cancelled = false;
    const room = new Room({
      adaptiveStream: true,
      dynacast: true,
    });

    const attachRemote = (track: RemoteTrack) => {
      if (track.kind === Track.Kind.Video && remoteVideoRef.current) {
        track.attach(remoteVideoRef.current);
      } else if (track.kind === Track.Kind.Audio && remoteAudioRef.current) {
        track.attach(remoteAudioRef.current);
      }
    };

    room
      .on(RoomEvent.TrackSubscribed, (track: RemoteTrack) => attachRemote(track))
      .on(
        RoomEvent.TrackUnsubscribed,
        (track: RemoteTrack, _pub: RemoteTrackPublication, _p: RemoteParticipant) => {
          track.detach();
        },
      )
      .on(RoomEvent.ParticipantConnected, () => setStatus('Connected'))
      .on(RoomEvent.Disconnected, () => endActive());

    (async () => {
      try {
        await room.connect(session.ws_url, session.token);
        if (cancelled) return;

        await room.localParticipant.setMicrophoneEnabled(true);
        if (wantVideo) await room.localParticipant.setCameraEnabled(true);

        // Attach own camera preview.
        if (wantVideo) {
          const camPub = room.localParticipant.getTrackPublication(Track.Source.Camera);
          if (camPub?.videoTrack && localVideoRef.current) {
            camPub.videoTrack.attach(localVideoRef.current);
          }
        }

        if (room.numParticipants > 1) setStatus('Connected');
        roomRef.current = room;
      } catch (e) {
        setError(`Could not connect: ${String((e as Error).message)}`);
      }
    })();

    return () => {
      cancelled = true;
      room.disconnect().catch(() => {});
    };
  }, [session.ws_url, session.token, wantVideo, endActive]);

  const toggleMute = async () => {
    const r = roomRef.current;
    if (!r) return;
    const next = !muted;
    setMuted(next);
    await r.localParticipant.setMicrophoneEnabled(!next);
  };

  const toggleCamera = async () => {
    const r = roomRef.current;
    if (!r) return;
    const next = !cameraOff;
    setCameraOff(next);
    await r.localParticipant.setCameraEnabled(!next);
  };

  return (
    <div className="fixed inset-0 z-50 bg-black flex flex-col">
      <div className="flex-1 relative">
        {wantVideo ? (
          <video
            ref={remoteVideoRef}
            autoPlay
            playsInline
            className="absolute inset-0 w-full h-full object-cover"
          />
        ) : (
          <div className="absolute inset-0 flex items-center justify-center text-white text-3xl">
            🔊 Audio call
          </div>
        )}
        <audio ref={remoteAudioRef} autoPlay />

        {wantVideo && (
          <video
            ref={localVideoRef}
            autoPlay
            playsInline
            muted
            className="absolute bottom-32 right-6 w-40 h-56 object-cover rounded-lg shadow-lg border-2 border-white/20"
          />
        )}

        <div className="absolute top-6 left-6 text-white">
          <div className="text-lg font-medium">{status}</div>
          {error && <div className="text-sm text-red-400 mt-1">{error}</div>}
          <div className="text-xs opacity-50 mt-1">room: {session.call.room_name}</div>
        </div>
      </div>

      <div className="bg-black/80 px-6 py-6 flex items-center justify-center gap-6">
        <button
          onClick={toggleMute}
          className={`w-14 h-14 rounded-full flex items-center justify-center text-2xl ${
            muted ? 'bg-white text-black' : 'bg-white/20 text-white'
          }`}
          title={muted ? 'Unmute' : 'Mute'}
        >
          {muted ? '🔇' : '🎤'}
        </button>
        {wantVideo && (
          <button
            onClick={toggleCamera}
            className={`w-14 h-14 rounded-full flex items-center justify-center text-2xl ${
              cameraOff ? 'bg-white text-black' : 'bg-white/20 text-white'
            }`}
            title={cameraOff ? 'Turn camera on' : 'Turn camera off'}
          >
            {cameraOff ? '📷' : '📸'}
          </button>
        )}
        <button
          onClick={endActive}
          className="w-14 h-14 rounded-full bg-red-600 text-white flex items-center justify-center text-2xl hover:bg-red-700"
          title="End call"
        >
          📞
        </button>
      </div>
    </div>
  );
}
