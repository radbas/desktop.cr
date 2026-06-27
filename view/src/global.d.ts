// webview remote call
declare function __call<P, R>(method: string, data: P): Promise<R>;

declare function __message<P>(topic: string, data: P): void;
