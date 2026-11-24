import './globals.ts';

const listeners = new Set<(topic: string, data: unknown) => void>();

window.__message = (topic, data) => listeners.forEach(listener => listener(topic, data));

/** calls `listener` with the topic and payload of every `Api#publish` */
export const onAnyTopic = (listener: (topic: string, data: unknown) => void) => {
  listeners.add(listener);
  return () => listeners.delete(listener);
};

/** calls `listener` with the payloads of one `Api#publish` topic */
export const onTopic = <T>(name: string, listener: (data: T) => void) =>
  onAnyTopic((topic, data) => topic === name && listener(data as T));
