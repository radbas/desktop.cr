import './globals.ts';

export class ApiError extends Error {
  override name = 'ApiError';
}

const isObject = (value: unknown): value is Record<string, unknown> =>
  typeof value === 'object' && value !== null;

/** what `call()` sends as raw bytes: a `Bytes` payload in Crystal (for a `Blob`, pass `await blob.arrayBuffer()`) */
export type Binary = ArrayBuffer | ArrayBufferView;

export type CallOptions<M = unknown> = {
  /** gets what the handler sends with `call.emit`, in order and before the result */
  onMessage?: (data: M) => void;
  /** aborting rejects the call with `signal.reason`; the handler sees `call.cancelled?` */
  signal?: AbortSignal;
};

/**
 * Calls a handler registered with `App#handle` (or `Api#handle`).
 * Rejects with `ApiError` when the handler fails.
 *
 * The payload goes as JSON; an `ArrayBuffer` or typed array goes as
 * raw bytes (a `Bytes` handler). A handler that returns `Bytes` resolves to
 * an `ArrayBuffer`. Large and binary calls go over `fetch`, without base64,
 * except on the dev server.
 */
export const call = async <R = unknown, M = unknown>(
  action: string,
  payload?: unknown,
  options: CallOptions<M> = {},
): Promise<R> => {
  try {
    return await __call(action, payload, options as CallOptions) as R;
  }
  catch (err) {
    // an abort keeps its reason (an `AbortError` by default)
    if (options.signal?.aborted && err === options.signal.reason) {
      throw err;
    }
    // a handler's error, `{ error: true, message }`
    if (isObject(err) && err.error === true) {
      throw new ApiError(String(err.message));
    }
    throw new ApiError(err instanceof Error ? err.message : String(err));
  }
};
