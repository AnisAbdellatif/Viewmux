/// The JavaScript half of the chat engine's host bridge, evaluated in every
/// runtime before any chat script.
///
/// It turns fjs's single `fjs.bridge_call` into the `host` object BetterChat's
/// core asks for — `{ fetch, WebSocket, setTimeout, clearTimeout, now }` —
/// plus the `onOps` and `onError` callbacks, a `console`, and `window`/`self` aliases for the
/// UMD wrappers and config.js. All of it is a thin message layer; every
/// decision (the host allow-list, the User-Agent, timeouts) is made in Dart.
///
/// The host functions are deliberately *not* globals. settings.js picks its
/// loading path by testing `typeof fetch`, and kick.js only falls back to
/// global `fetch`/`WebSocket` when it is not handed its own; core.js hands the
/// host's over. A global `fetch` here would send settings.js down the browser
/// path, fetching `/defaults.json` from nowhere.
///
/// Traffic is batched in both directions. Outgoing calls are queued and sent
/// as one JSON string per microtask turn, which also guarantees they arrive in
/// the order script code made them (a `send` after an `open`, a `clearTimeout`
/// after its `setTimeout`) — each `bridge_call` is its own Rust future, and
/// nothing in fjs promises they reach Dart in the order they were made.
/// Incoming events arrive through `__viewmux.deliver(json)`, one call per batch.
///
/// `__CORE_GLOBAL__` is replaced with the JSON-quoted name of the global the
/// core script defines.
library;

const hostPrelude = r'''
(() => {
  'use strict';
  const g = globalThis;
  const bridge = g.fjs.bridge_call;
  // Script code talks to the host through `host`, never the raw bridge: the
  // outbox is what keeps calls in order.
  try { delete g.fjs; } catch (_) {}

  const CORE_GLOBAL = __CORE_GLOBAL__;
  let nextId = 1;
  let outbox = [];
  let flushQueued = false;

  // QuickJS's `stack` is the frames alone, without the message.
  const describe = (e) => (e && e.stack ? String(e) + '\n' + e.stack : String(e));

  // One unserializable message (a cyclic op, say) must not sink the batch
  // it travels with, so fall back to encoding message by message.
  function encode(batch) {
    try {
      return JSON.stringify(batch);
    } catch (_) {
      return '[' + batch.map((m) => {
        try {
          return JSON.stringify(m);
        } catch (e) {
          return JSON.stringify(['log', 'error', 'dropped ' + m[0] + ': ' + describe(e)]);
        }
      }).join(',') + ']';
    }
  }

  function flush() {
    flushQueued = false;
    const batch = outbox;
    outbox = [];
    // Rejected only while the engine is shutting down; nothing to report then.
    bridge(encode(batch)).catch(() => {});
  }

  function post(message) {
    outbox.push(message);
    if (!flushQueued) {
      flushQueued = true;
      Promise.resolve().then(flush);
    }
  }

  function guard(fn, ...args) {
    try {
      fn(...args);
    } catch (e) {
      post(['log', 'error', describe(e)]);
    }
  }

  // --- console -------------------------------------------------------------
  const log = (level) => (...args) =>
    post(['log', level, args.map((a) =>
      typeof a === 'string' ? a : a instanceof Error ? describe(a) : safeJson(a)).join(' ')]);
  function safeJson(value) {
    try { return JSON.stringify(value); } catch (_) { return String(value); }
  }
  g.console = {
    log: log('info'), info: log('info'), debug: log('debug'),
    warn: log('warn'), error: log('error'),
  };

  // --- timers --------------------------------------------------------------
  const timers = new Map();
  const setTimeout = (fn, ms, ...args) => {
    const id = nextId++;
    if (typeof fn !== 'function') return id;
    timers.set(id, () => fn(...args));
    const delay = Number(ms);
    post(['timer', id, Number.isFinite(delay) && delay > 0 ? Math.floor(delay) : 0]);
    return id;
  };
  const clearTimeout = (id) => {
    if (timers.delete(id)) post(['untimer', id]);
  };

  // --- fetch ---------------------------------------------------------------
  const fetches = new Map();
  function headerObject(headers) {
    const out = {};
    if (!headers) return out;
    if (typeof headers.forEach === 'function' && !Array.isArray(headers)) {
      headers.forEach((v, k) => { out[String(k)] = String(v); });
    } else if (Array.isArray(headers)) {
      for (const [k, v] of headers) out[String(k)] = String(v);
    } else {
      for (const k of Object.keys(headers)) out[k] = String(headers[k]);
    }
    return out;
  }
  function response(status, body) {
    return {
      ok: status >= 200 && status < 300,
      status,
      text: () => Promise.resolve(body),
      json: () => Promise.resolve().then(() => JSON.parse(body)),
    };
  }
  const fetch = (input, init = {}) => new Promise((resolve, reject) => {
    const id = nextId++;
    fetches.set(id, { resolve, reject });
    const url = typeof input === 'string' ? input : String(input && input.url || input);
    post(['fetch', id, url, String(init.method || 'GET').toUpperCase(),
      headerObject(init.headers), init.body == null ? null : String(init.body)]);
  });

  // --- WebSocket -----------------------------------------------------------
  const sockets = new Map();
  class HostWebSocket {
    constructor(url) {
      this.url = String(url);
      this.readyState = 0;
      this.onopen = null;
      this.onmessage = null;
      this.onclose = null;
      this.onerror = null;
      this._id = nextId++;
      sockets.set(this._id, this);
      post(['ws', this._id, this.url]);
    }
    send(data) {
      if (this.readyState === 0) throw new Error('WebSocket is still connecting');
      if (this.readyState !== 1) return;
      post(['wsSend', this._id, String(data)]);
    }
    close(code, reason) {
      if (this.readyState >= 2) return;
      this.readyState = 2;
      post(['wsClose', this._id, code == null ? null : Number(code),
        reason == null ? null : String(reason)]);
    }
  }
  HostWebSocket.CONNECTING = 0;
  HostWebSocket.OPEN = 1;
  HostWebSocket.CLOSING = 2;
  HostWebSocket.CLOSED = 3;

  function fire(socket, handler, event) {
    if (typeof socket[handler] === 'function') guard(() => socket[handler](event));
  }

  // --- host object and core binding ---------------------------------------
  const host = Object.freeze({
    fetch,
    WebSocket: HostWebSocket,
    setTimeout,
    clearTimeout,
    now: () => Date.now(),
  });
  const onOps = (ops) => post(['ops', ops]);
  // onOps above only queues, so this should never be called; if it is, the
  // reason belongs in the log rather than on a timer of its own.
  const onError = (e) => post(['log', 'error', 'onOps failed: ' + describe(e)]);
  g.window = g;
  g.self = g;

  // One chat session per runtime, made by the core's createChatSession.
  let session = null;
  function startSession(options) {
    const core = g[CORE_GLOBAL];
    if (!core || typeof core.createChatSession !== 'function') {
      throw new Error(CORE_GLOBAL + '.createChatSession is not defined');
    }
    if (session) session.stop();
    session = core.createChatSession(Object.assign({}, options, { host, onOps, onError }));
    return session.start();
  }

  // '@start' makes the session; '@session' calls a method on it; '@get'
  // reads a dotted path from the global scope; anything else names a global
  // (BetterChatSettings, say) to call a method on.
  function call(target, method, args) {
    if (target === '@start') return startSession(args[0]);
    if (target === '@get') {
      return method.split('.').reduce((value, key) => (value == null ? undefined : value[key]), g);
    }
    const receiver = target === '@session' ? session : g[target];
    if (receiver == null) {
      throw new Error(target === '@session'
        ? 'No chat session yet: call start first' : target + ' is not defined');
    }
    if (typeof receiver[method] !== 'function') {
      throw new Error((target === '@session' ? 'session' : target) + ' has no method ' + method);
    }
    return receiver[method](...args);
  }

  const events = {
    timer(id) {
      const fn = timers.get(id);
      if (!fn) return;
      timers.delete(id);
      guard(fn);
    },
    fetchOk(id, status, body) {
      const p = fetches.get(id);
      if (!p) return;
      fetches.delete(id);
      p.resolve(response(status, body));
    },
    fetchErr(id, message) {
      const p = fetches.get(id);
      if (!p) return;
      fetches.delete(id);
      p.reject(new TypeError(message));
    },
    wsOpen(id) {
      const s = sockets.get(id);
      // Closed by script before the handshake finished: Dart closes it.
      if (!s || s.readyState !== 0) return;
      s.readyState = 1;
      fire(s, 'onopen', { type: 'open' });
    },
    wsMessage(id, data) {
      const s = sockets.get(id);
      if (s && s.readyState === 1) fire(s, 'onmessage', { type: 'message', data });
    },
    wsError(id, message) {
      const s = sockets.get(id);
      if (s) fire(s, 'onerror', { type: 'error', message });
    },
    wsClosed(id, code, reason) {
      const s = sockets.get(id);
      if (!s) return;
      sockets.delete(id);
      s.readyState = 3;
      fire(s, 'onclose', { type: 'close', code, reason, wasClean: code !== 1006 });
    },
  };

  g.__viewmux = Object.freeze({
    host,
    deliver(json) {
      for (const [kind, ...args] of JSON.parse(json)) {
        const handler = events[kind];
        if (handler) guard(handler, ...args);
      }
    },
    invoke(callId, target, method, argsJson) {
      new Promise((resolve) => resolve(call(target, method, JSON.parse(argsJson))))
        .then((value) => {
          // Encoded here so an unserializable result fails this call
          // rather than being dropped and leaving Dart waiting forever.
          const json = JSON.stringify(value === undefined ? null : value);
          post(['reply', callId, true, json]);
        })
        .catch((e) => post(['reply', callId, false, describe(e)]));
    },
  });
})();
''';
