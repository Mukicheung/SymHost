/**
 * 零依赖 Chrome DevTools Protocol (CDP) 客户端
 * 优先使用 Node 22+ 原生全局 WebSocket，在 Node 20 LTS 下自动启用内置 RFC 6455 客户端实现
 */
import http from "node:http";
import crypto from "node:crypto";

class MinimalWebSocket {
  constructor(urlStr) {
    this.url = new URL(urlStr);
    this.listeners = { open: [], message: [], close: [], error: [] };
    this.socket = null;
    this.readyState = 0; // 0 CONNECTING, 1 OPEN, 2 CLOSING, 3 CLOSED
    this.rxBuffer = Buffer.alloc(0);
    this.fragChunks = [];
    this.fragOpcode = 0;
    this._connect();
  }

  addEventListener(type, fn) {
    if (this.listeners[type]) this.listeners[type].push(fn);
  }

  _emit(type, payload) {
    for (const fn of this.listeners[type] || []) {
      try { fn(payload); } catch {}
    }
  }

  _connect() {
    const key = crypto.randomBytes(16).toString("base64");
    const req = http.request({
      hostname: this.url.hostname || "127.0.0.1",
      port: Number(this.url.port || 80),
      path: (this.url.pathname || "/") + (this.url.search || ""),
      method: "GET",
      headers: {
        Connection: "Upgrade",
        Upgrade: "websocket",
        "Sec-WebSocket-Version": "13",
        "Sec-WebSocket-Key": key,
      },
    });

    req.on("upgrade", (res, socket, head) => {
      const expected = crypto
        .createHash("sha1")
        .update(key + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11")
        .digest("base64");
      if (res.headers["sec-websocket-accept"] !== expected) {
        socket.destroy();
        this.readyState = 3;
        this._emit("error", new Error("Invalid Sec-WebSocket-Accept"));
        return;
      }
      this.socket = socket;
      this.readyState = 1;
      socket.setNoDelay(true);
      if (head && head.length > 0) {
        this._onData(head);
      }
      socket.on("data", (chunk) => this._onData(chunk));
      socket.on("error", (err) => this._emit("error", err));
      socket.on("close", () => {
        this.readyState = 3;
        this._emit("close", {});
      });
      this._emit("open", {});
    });

    req.on("response", (res) => {
      res.resume();
      this.readyState = 3;
      this._emit("error", new Error(`Unexpected HTTP ${res.statusCode}`));
    });

    req.on("error", (err) => {
      this.readyState = 3;
      this._emit("error", err);
    });

    req.end();
  }

  _onData(chunk) {
    this.rxBuffer = Buffer.concat([this.rxBuffer, chunk]);
    while (this.rxBuffer.length >= 2) {
      const b0 = this.rxBuffer[0];
      const b1 = this.rxBuffer[1];
      const fin = (b0 & 0x80) !== 0;
      const opcode = b0 & 0x0f;
      const masked = (b1 & 0x80) !== 0;
      let payloadLen = b1 & 0x7f;
      let offset = 2;

      if (payloadLen === 126) {
        if (this.rxBuffer.length < 4) return;
        payloadLen = this.rxBuffer.readUInt16BE(2);
        offset = 4;
      } else if (payloadLen === 127) {
        if (this.rxBuffer.length < 10) return;
        payloadLen = Number(this.rxBuffer.readBigUInt64BE(2));
        offset = 10;
      }

      const maskLen = masked ? 4 : 0;
      if (this.rxBuffer.length < offset + maskLen + payloadLen) return;

      let payload = this.rxBuffer.subarray(offset + maskLen, offset + maskLen + payloadLen);
      if (masked) {
        const mask = this.rxBuffer.subarray(offset, offset + 4);
        const unmasked = Buffer.allocUnsafe(payloadLen);
        for (let i = 0; i < payloadLen; i++) {
          unmasked[i] = payload[i] ^ mask[i & 3];
        }
        payload = unmasked;
      } else {
        payload = Buffer.from(payload);
      }
      this.rxBuffer = this.rxBuffer.subarray(offset + maskLen + payloadLen);

      if (opcode === 0x8) {
        this.close();
        return;
      } else if (opcode === 0x9) {
        this._sendFrame(0x0a, payload);
      } else if (opcode === 0x01 || opcode === 0x02) {
        if (fin) {
          this._emit("message", { data: payload.toString("utf8") });
        } else {
          this.fragOpcode = opcode;
          this.fragChunks = [payload];
        }
      } else if (opcode === 0x00) {
        this.fragChunks.push(payload);
        if (fin) {
          const full = Buffer.concat(this.fragChunks);
          this.fragChunks = [];
          this._emit("message", { data: full.toString("utf8") });
        }
      }
    }
  }

  _sendFrame(opcode, payloadBuf) {
    if (!this.socket || this.readyState !== 1) throw new Error("WebSocket is not open");
    const len = payloadBuf.length;
    let header;
    if (len < 126) {
      header = Buffer.allocUnsafe(2);
      header[0] = 0x80 | opcode;
      header[1] = 0x80 | len;
    } else if (len < 65536) {
      header = Buffer.allocUnsafe(4);
      header[0] = 0x80 | opcode;
      header[1] = 0x80 | 126;
      header.writeUInt16BE(len, 2);
    } else {
      header = Buffer.allocUnsafe(10);
      header[0] = 0x80 | opcode;
      header[1] = 0x80 | 127;
      header.writeBigUInt64BE(BigInt(len), 2);
    }
    const mask = crypto.randomBytes(4);
    const maskedPayload = Buffer.allocUnsafe(len);
    for (let i = 0; i < len; i++) {
      maskedPayload[i] = payloadBuf[i] ^ mask[i & 3];
    }
    this.socket.write(Buffer.concat([header, mask, maskedPayload]));
  }

  send(data) {
    const buf = Buffer.isBuffer(data) ? data : Buffer.from(String(data), "utf8");
    this._sendFrame(0x01, buf);
  }

  close() {
    if (this.readyState === 3) return;
    if (this.socket && this.readyState === 1) {
      try { this._sendFrame(0x08, Buffer.alloc(0)); } catch {}
    }
    this.readyState = 3;
    try { this.socket?.destroy(); } catch {}
  }
}

const WSImpl = globalThis.WebSocket || MinimalWebSocket;

export async function listCdpTargets(port) {
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), 1500);
  try {
    const res = await fetch(`http://127.0.0.1:${port}/json/list`, {
      signal: controller.signal,
    });
    if (!res.ok) return [];
    const targets = await res.json();
    return Array.isArray(targets) ? targets : [];
  } catch {
    return [];
  } finally {
    clearTimeout(timer);
  }
}

export async function getCdpVersion(port) {
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), 1200);
  try {
    const res = await fetch(`http://127.0.0.1:${port}/json/version`, {
      signal: controller.signal,
    });
    if (!res.ok) return null;
    return await res.json();
  } catch {
    return null;
  } finally {
    clearTimeout(timer);
  }
}

export class CdpSession {
  constructor(wsUrl, { onClose, onError, onEvent } = {}) {
    this.wsUrl = wsUrl;
    this.ws = null;
    this.nextId = 1;
    this.pending = new Map();
    this.onClose = onClose;
    this.onError = onError;
    this.onEvent = onEvent;
    this.connected = false;
  }

  connect() {
    return new Promise((resolve, reject) => {
      const ws = new WSImpl(this.wsUrl);
      this.ws = ws;

      const timeout = setTimeout(() => {
        if (!this.connected) {
          try { ws.close(); } catch {}
          reject(new Error(`CDP connect timeout: ${this.wsUrl}`));
        }
      }, 4000);

      ws.addEventListener("open", () => {
        clearTimeout(timeout);
        this.connected = true;
        resolve();
      });

      ws.addEventListener("message", (evt) => {
        let msg;
        try {
          msg = JSON.parse(typeof evt.data === "string" ? evt.data : String(evt.data));
        } catch {
          return;
        }
        if (msg.id && this.pending.has(msg.id)) {
          const { resolve: res, reject: rej } = this.pending.get(msg.id);
          this.pending.delete(msg.id);
          if (msg.error) {
            rej(new Error(msg.error.message || JSON.stringify(msg.error)));
          } else {
            res(msg.result);
          }
        } else if (msg.method && this.onEvent) {
          this.onEvent(msg.method, msg.params);
        }
      });

      ws.addEventListener("close", () => {
        clearTimeout(timeout);
        this.connected = false;
        for (const [, { reject: rej }] of this.pending) {
          rej(new Error("CDP connection closed"));
        }
        this.pending.clear();
        if (this.onClose) this.onClose();
      });

      ws.addEventListener("error", (err) => {
        clearTimeout(timeout);
        if (!this.connected) {
          reject(err);
        }
        if (this.onError) this.onError(err);
      });
    });
  }

  send(method, params = {}) {
    if (!this.ws || !this.connected) {
      return Promise.reject(new Error("CDP not connected"));
    }
    const id = this.nextId++;
    return new Promise((resolve, reject) => {
      const timer = setTimeout(() => {
        if (this.pending.has(id)) {
          this.pending.delete(id);
          reject(new Error(`CDP call timeout: ${method}`));
        }
      }, 12000);

      this.pending.set(id, {
        resolve: (v) => { clearTimeout(timer); resolve(v); },
        reject: (e) => { clearTimeout(timer); reject(e); },
      });

      try {
        this.ws.send(JSON.stringify({ id, method, params }));
      } catch (err) {
        clearTimeout(timer);
        this.pending.delete(id);
        reject(err);
      }
    });
  }

  close() {
    this.connected = false;
    try { this.ws?.close(); } catch {}
  }
}
