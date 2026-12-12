// Сервер-посредник для онлайна «Bug League».
// Хост создаёт комнату и получает код (например, KQXB), друзья входят по коду.
// Сервер ничего не считает: просто пересылает пакеты Godot между игроками комнаты.
//
// Протокол (WebSocket):
//   текст  -> {"op":"host","code":""} | {"op":"join","code":"KQXB","id":123} | {"op":"kick","id":123}
//   текст  <- {"op":"hosted","code"} | {"op":"joined","code"} | {"op":"peer_connected","id"}
//             {"op":"peer_disconnected","id"} | {"op":"error","msg"}
//   двоичный: первые 4 байта — кому (int32 LE: >0 игрок, 0 все, <0 все кроме), дальше пакет Godot.
//             Сервер заменяет первые 4 байта на id отправителя и пересылает.

const http = require("http");
const { WebSocketServer } = require("ws");

const PORT = process.env.PORT || 8080;
const MAX_PLAYERS = 4;
const LETTERS = "ABCDEFGHJKLMNPQRSTUVWXYZ"; // без I и O, чтобы не путать с 1 и 0
const rooms = new Map(); // код -> { code, peers: Map<id, ws> }

const server = http.createServer((req, res) => {
  res.writeHead(200, { "Content-Type": "text/plain; charset=utf-8" });
  res.end(`Bug League relay is running. Rooms: ${rooms.size}\n`);
});
const wss = new WebSocketServer({ server, maxPayload: 1 << 20 });

function newCode() {
  for (;;) {
    let code = "";
    for (let i = 0; i < 4; i++) code += LETTERS[Math.floor(Math.random() * LETTERS.length)];
    if (!rooms.has(code)) return code;
  }
}

function send(ws, obj) {
  if (ws && ws.readyState === 1) ws.send(JSON.stringify(obj));
}

wss.on("connection", (ws) => {
  ws.room = null;
  ws.peerId = 0;
  ws.isAlive = true;
  ws.on("pong", () => (ws.isAlive = true));

  ws.on("message", (data, isBinary) => {
    const room = ws.room;
    if (isBinary) {
      if (!room || data.length < 4) return;
      const target = data.readInt32LE(0);
      const out = Buffer.from(data);
      out.writeInt32LE(ws.peerId, 0);
      if (target > 0) {
        const t = room.peers.get(target);
        if (t && t.readyState === 1) t.send(out, { binary: true });
      } else {
        for (const [id, t] of room.peers) {
          if (id !== ws.peerId && id !== -target && t.readyState === 1) t.send(out, { binary: true });
        }
      }
      return;
    }

    let msg;
    try {
      msg = JSON.parse(data.toString());
    } catch {
      return;
    }
    if (msg.op === "host" && !room) {
      let code = String(msg.code || "").toUpperCase().replace(/[^A-Z0-9]/g, "").slice(0, 8);
      if (!code || rooms.has(code)) code = newCode();
      const r = { code, peers: new Map([[1, ws]]) };
      rooms.set(code, r);
      ws.room = r;
      ws.peerId = 1;
      send(ws, { op: "hosted", code });
      console.log(`room ${code} opened (${rooms.size} rooms)`);
    } else if (msg.op === "join" && !room) {
      const code = String(msg.code || "").toUpperCase().trim();
      const r = rooms.get(code);
      const id = Number(msg.id);
      if (!r) return send(ws, { op: "error", msg: `Room ${code} not found. Check the code.` });
      if (r.peers.size >= MAX_PLAYERS) return send(ws, { op: "error", msg: "The room is full (4/4)." });
      if (!Number.isInteger(id) || id < 2 || r.peers.has(id)) return send(ws, { op: "error", msg: "Couldn't join, try again." });
      r.peers.set(id, ws);
      ws.room = r;
      ws.peerId = id;
      send(ws, { op: "joined", code });
      send(r.peers.get(1), { op: "peer_connected", id });
    } else if (msg.op === "kick" && room && ws.peerId === 1) {
      const t = room.peers.get(Number(msg.id));
      if (t) t.close();
    }
  });

  ws.on("close", () => {
    const r = ws.room;
    if (!r) return;
    r.peers.delete(ws.peerId);
    if (ws.peerId === 1) {
      for (const t of r.peers.values()) {
        send(t, { op: "peer_disconnected", id: 1 });
        t.close();
      }
      rooms.delete(r.code);
      console.log(`room ${r.code} closed (${rooms.size} rooms)`);
    } else {
      send(r.peers.get(1), { op: "peer_disconnected", id: ws.peerId });
    }
  });
});

// Пинг раз в 30 с: отваливаем «мёртвые» соединения и не даём хостингу закрыть живые.
setInterval(() => {
  for (const ws of wss.clients) {
    if (!ws.isAlive) {
      ws.terminate();
      continue;
    }
    ws.isAlive = false;
    ws.ping();
  }
}, 30000);

server.listen(PORT, () => console.log(`Bug League relay listening on :${PORT}`));
