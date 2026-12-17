import { randomUUID } from 'node:crypto';

export function sessionCreatedEvent() {
  return {
    type: 'session.created',
    event_id: `evt_${randomUUID()}`,
    session: { type: 'realtime', instructions: '' },
  };
}

export function sessionUpdatedEvent() {
  return {
    type: 'session.updated',
    event_id: `evt_${randomUUID()}`,
    session: { type: 'realtime' },
  };
}

export function errorEvent(message) {
  return { type: 'error', error: { type: 'server_error', message: String(message || '') } };
}

export function audioDeltaEvent(delta) {
  return { type: 'response.output_audio.delta', delta };
}

export function outputTranscriptDelta(delta) {
  return { type: 'response.output_audio_transcript.delta', delta };
}

export function inputTranscriptDelta(delta) {
  return { type: 'conversation.item.input_audio_transcription.delta', item_id: 'current', delta };
}

export function inputTranscriptDone(transcript) {
  return { type: 'conversation.item.input_audio_transcription.completed', item_id: 'current', transcript };
}

export function speechStartedEvent() {
  return { type: 'input_audio_buffer.speech_started' };
}

export function responseDoneEvents() {
  return [{ type: 'response.done' }];
}

/** data URL or raw base64 from a conversation.item.create image part. */
export function imageFromContent(content) {
  const parts = Array.isArray(content) ? content : [];
  for (const part of parts) {
    if (!part || part.type !== 'input_image') continue;
    const raw = part.image_url && typeof part.image_url === 'object' ? part.image_url.url : part.image_url;
    const url = String(raw || '');
    const match = /^data:([^;]+);base64,([\s\S]+)$/.exec(url);
    if (match) return { mime: match[1], data: match[2], text: textFromContent(parts) };
    if (url) return { mime: 'image/jpeg', data: url, text: textFromContent(parts) };
  }
  return null;
}

function textFromContent(parts) {
  const text = parts.filter((p) => p && p.type === 'input_text' && p.text).map((p) => p.text).join(' ').trim();
  return text;
}

/**
 * One client event, as the glasses app sends it, turned into a local operation.
 * App instructions are not returned: Jarvis rules replace them.
 */
export function interpretClientEvent(msg) {
  if (!msg || typeof msg !== 'object') return { op: 'ignore' };
  switch (msg.type) {
    case 'session.update':
      return { op: 'session.update' };
    case 'input_audio_buffer.append': {
      const audio = String(msg.audio || '');
      if (!audio) return { op: 'ignore' };
      return { op: 'audio', pcm: Buffer.from(audio, 'base64') };
    }
    case 'conversation.item.create': {
      const content = Array.isArray(msg.item?.content) ? msg.item.content : [];
      const image = imageFromContent(content);
      if (image) return { op: 'image', ...image };
      const text = textFromContent(content);
      if (text) return { op: 'text', text };
      return { op: 'ignore' };
    }
    case 'response.cancel':
      return { op: 'cancel' };
    case 'response.create':
      return { op: 'respond' };
    case 'jarvis.phone_action_result':
      return { op: 'phone_result', id: String(msg.id || ''), result: String(msg.result || '') };
    default:
      return { op: 'ignore' };
  }
}

/** Gemini Live server messages as OpenAI Realtime events plus the finished transcript pieces. */
export function geminiToClientEvents(message, buffers) {
  const events = [];
  const speech = { user: null, jarvis: null };
  const sc = message?.serverContent;
  if (sc?.inputTranscription?.text) {
    buffers.user.add(sc.inputTranscription.text);
    events.push(inputTranscriptDelta(sc.inputTranscription.text));
  }
  if (sc?.inputTranscription?.finished) {
    const text = buffers.user.flush();
    if (text) {
      events.push(inputTranscriptDone(text));
      speech.user = text;
    }
  }
  if (sc?.interrupted) {
    buffers.jarvis.flush();
    events.push(speechStartedEvent());
    return { events, speech };
  }
  const parts = sc?.modelTurn?.parts || [];
  for (const part of parts) {
    const data = part?.inlineData?.data;
    if (data) events.push(audioDeltaEvent(data));
  }
  if (sc?.outputTranscription?.text) {
    buffers.jarvis.add(sc.outputTranscription.text);
    events.push(outputTranscriptDelta(sc.outputTranscription.text));
  }
  if (sc?.modelTurn || sc?.outputTranscription || message?.toolCall) {
    const pending = buffers.user.text;
    if (pending && !speech.user) {
      const text = buffers.user.flush();
      if (text) {
        events.push(inputTranscriptDone(text));
        speech.user = text;
      }
    }
  }
  if (sc?.turnComplete) {
    const said = buffers.jarvis.flush();
    if (said) speech.jarvis = said;
    events.push(...responseDoneEvents());
  }
  return { events, speech };
}
