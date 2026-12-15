(() => {
  const originalCreateRoom = createRoom;
  const originalJoinRoom = joinRoom;
  const originalLoadRoom = loadRoom;
  const originalRefreshRoom = refreshRoom;
  const originalShowGame = showGame;
  const originalShowLobby = showLobby;

  let snakeView = null;
  let snakeChannel = null;
  let snakeTickTimer = null;
  let snakeTickBusy = false;
  let snakeActionBusy = false;
  let snakeRefreshSeq = 0;

  const colors = ["#e9c878", "#69d6a8", "#f07b72", "#82b8f5"];

  async function snakeInvoke(body) {
    const { data, error } = await sb.functions.invoke("snake-arena", { body });
    if (error) throw new Error(data?.error || error.message || "Snake Arena request failed.");
    if (data?.error) throw new Error(data.error);
    return data;
  }

  function snakeCleanup() {
    if (snakeTickTimer) clearInterval(snakeTickTimer);
    snakeTickTimer = null;
    if (snakeChannel) sb.removeChannel(snakeChannel);
    snakeChannel = null;
    snakeView = null;
    snakeTickBusy = false;
    snakeActionBusy = false;
    snakeRefreshSeq += 1;
  }

  function snakeShow() {
    $("lobby").classList.add("hidden");
    $("game").classList.add("hidden");
    $("rummyGame").classList.add("hidden");
    $("dominoGame").classList.add("hidden");
    $("kharbgaGame").classList.add("hidden");
    $("chessGame").classList.add("hidden");
    $("snakeArenaGame").classList.remove("hidden");
  }

  function snakeDraw(publicState) {
    const canvas = $("snakeCanvas");
    const ctx = canvas?.getContext("2d");
    if (!ctx) return;
    const size = Number(publicState.gridSize || 20);
    const cell = canvas.width / size;
    ctx.clearRect(0, 0, canvas.width, canvas.height);
    ctx.fillStyle = "#07372d";
    ctx.fillRect(0, 0, canvas.width, canvas.height);
    ctx.strokeStyle = "rgba(255,255,255,.075)";
    ctx.lineWidth = 1;
    for (let i = 1; i < size; i += 1) {
      const point = i * cell;
      ctx.beginPath(); ctx.moveTo(point, 0); ctx.lineTo(point, canvas.height); ctx.stroke();
      ctx.beginPath(); ctx.moveTo(0, point); ctx.lineTo(canvas.width, point); ctx.stroke();
    }
    if (publicState.food) {
      const food = publicState.food;
      ctx.fillStyle = "#ff765e";
      ctx.beginPath();
      ctx.arc((food.x + .5) * cell, (food.y + .5) * cell, cell * .31, 0, Math.PI * 2);
      ctx.fill();
    }
    for (const player of publicState.players || []) {
      if (!Array.isArray(player.snake)) continue;
      const color = colors[(player.seat - 1) % colors.length];
      player.snake.forEach((point, index) => {
        const inset = index === 0 ? 1.5 : 3;
        ctx.fillStyle = player.alive ? color : "#78817d";
        ctx.globalAlpha = player.alive ? (index === 0 ? 1 : .78) : .35;
        ctx.fillRect(point.x * cell + inset, point.y * cell + inset, cell - inset * 2, cell - inset * 2);
        if (index === 0 && player.alive) {
          ctx.strokeStyle = "#fff8e9";
          ctx.lineWidth = 2;
          ctx.strokeRect(point.x * cell + 2, point.y * cell + 2, cell - 4, cell - 4);
        }
      });
    }
    ctx.globalAlpha = 1;
  }

  function snakeRender() {
    if (!snakeView) return;
    const p = snakeView.public || {};
    const players = p.players || [];
    const seat = Number(snakeView.seat);
    $("snakeRoomLabel").textContent = "ROOM " + (snakeView.code || "------");
    const waiting = snakeView.status === "waiting";
    const finished = snakeView.status === "finished" || p.phase === "finished";
    $("snakeStatus").textContent = waiting
      ? "WAITING FOR PLAYERS"
      : finished ? "ARENA FINISHED · TICK " + (p.tick || 0)
      : "LIVE SNAKE ARENA · TICK " + (p.tick || 0);
    $("snakePlayers").replaceChildren(...players.map((player) => {
      const item = document.createElement("div");
      item.className = "snake-player" + (Number(player.seat) === seat ? " active" : "");
      const name = document.createElement("strong");
      name.textContent = (player.name || "Player " + player.seat) + (Number(player.seat) === seat ? " · YOU" : "");
      const score = document.createElement("small");
      score.textContent = player.snake
        ? (player.alive ? "Alive" : "Out") + " · " + (player.score || 0) + " food"
        : "Joined";
      item.append(name, score);
      return item;
    }));
    snakeDraw(p);
    $("snakeLog").textContent = p.lastAction || (waiting
      ? "Share the room code and wait for the other players."
      : "Use arrow keys, WASD, or the direction buttons to steer.");
    $("snakeBack").classList.toggle("hidden", !finished);
    if (snakeView.status === "playing" && !finished) {
      if (!snakeTickTimer) snakeTickTimer = setInterval(snakeTick, 200);
    } else if (snakeTickTimer) {
      clearInterval(snakeTickTimer);
      snakeTickTimer = null;
    }
  }

  async function snakeRefresh() {
    if (!current || current.gameType !== "snake") return null;
    const seq = ++snakeRefreshSeq;
    const data = await snakeInvoke({ action: "get", code: current.code, token: current.token });
    if (seq === snakeRefreshSeq) {
      snakeView = data;
      snakeRender();
    }
    return data;
  }

  function snakeSubscribe() {
    if (snakeChannel) sb.removeChannel(snakeChannel);
    snakeChannel = sb.channel("snake-room-" + current.code)
      .on("postgres_changes", {
        event: "UPDATE", schema: "public", table: "chk_rooms",
        filter: "code=eq." + current.code,
      }, (payload) => {
        if (!current || payload.new?.code !== current.code || !snakeView) return;
        snakeView.status = payload.new.status;
        snakeView.public = payload.new.public_state;
        snakeRender();
      }).subscribe();
  }

  async function snakeLoad() {
    if (!current) return;
    await snakeRefresh();
    snakeShow();
    snakeRender();
    snakeSubscribe();
  }

  async function snakeCreate() {
    try {
      err("");
      const name = $("nickname").value.trim();
      if (!name) throw new Error("Enter your nickname first.");
      const data = await snakeInvoke({
        action: "create", name, maxPlayers: Number($("snakeMaxPlayers").value || 2),
      });
      current = { code: data.code, token: data.token, gameType: "snake" };
      localStorage.setItem("chk_session", JSON.stringify(current));
      localStorage.removeItem("chess_session");
      await snakeLoad();
    } catch (error) {
      err(error?.message || "Could not create the Snake Arena room.");
    }
  }

  async function snakeJoin() {
    try {
      err("");
      const name = $("nickname").value.trim();
      const code = $("roomcode").value.trim().toUpperCase();
      if (!name) throw new Error("Enter your nickname first.");
      if (!/^[A-Z0-9]{6}$/.test(code)) throw new Error("Enter the six-character room code.");
      const data = await snakeInvoke({ action: "join", name, code });
      current = { code: data.code, token: data.token, gameType: "snake" };
      localStorage.setItem("chk_session", JSON.stringify(current));
      localStorage.removeItem("chess_session");
      await snakeLoad();
    } catch (error) {
      err(error?.message || "Could not join the Snake Arena room.");
    }
  }

  async function snakeTick() {
    if (!current || current.gameType !== "snake" || !snakeView ||
        snakeView.status !== "playing" || snakeTickBusy) return;
    snakeTickBusy = true;
    try {
      const data = await snakeInvoke({ action: "tick", code: current.code, token: current.token });
      if (current?.gameType === "snake") {
        snakeView = data;
        snakeRender();
      }
    } catch (error) {
      const message = error?.message || "Arena tick failed.";
      if (!/not due|game changed/i.test(message)) $("snakeLog").textContent = message;
    } finally {
      snakeTickBusy = false;
    }
  }

  async function snakeDirection(direction) {
    if (!current || current.gameType !== "snake" || !snakeView ||
        snakeView.status !== "playing" || snakeActionBusy) return;
    snakeActionBusy = true;
    try {
      const data = await snakeInvoke({
        action: "direction", code: current.code, token: current.token, direction,
      });
      if (current?.gameType === "snake") {
        snakeView = data;
        snakeRender();
      }
    } catch (error) {
      const message = error?.message || "Direction was not accepted.";
      $("snakeLog").textContent = message;
      if (/game changed/i.test(message)) snakeRefresh().catch(() => {});
    } finally {
      snakeActionBusy = false;
    }
  }

  async function snakeCopy() {
    if (!current) return;
    const link = location.origin + location.pathname + "?room=" + current.code + "&game=snake";
    try {
      await navigator.clipboard.writeText("Join my Snake Arena room " + current.code + " : " + link);
      $("snakeCopy").textContent = "Copied!";
      setTimeout(() => { $("snakeCopy").textContent = "Copy invite"; }, 1600);
    } catch (_) {
      prompt("Copy this Snake Arena invite:", link);
    }
  }

  function snakeLeave() {
    localStorage.removeItem("chk_session");
    history.replaceState({}, "", location.pathname);
    showLobby();
  }

  createRoom = async () => selectedGame === "snake" ? snakeCreate() : originalCreateRoom();
  joinRoom = async () => selectedGame === "snake" ? snakeJoin() : originalJoinRoom();
  loadRoom = async () => current?.gameType === "snake" ? snakeLoad() : originalLoadRoom();
  refreshRoom = async () => current?.gameType === "snake" ? snakeRefresh() : originalRefreshRoom();
  showGame = () => current?.gameType === "snake" ? snakeShow() : originalShowGame();
  showLobby = () => {
    snakeCleanup();
    $("snakeArenaGame").classList.add("hidden");
    originalShowLobby();
  };

  $("create").onclick = createRoom;
  $("join").onclick = joinRoom;
  $("snakeCopy").addEventListener("click", snakeCopy);
  $("snakeLeave").addEventListener("click", snakeLeave);
  $("snakeRefresh").addEventListener("click", () => snakeRefresh().catch((error) => {
    $("snakeLog").textContent = error?.message || "Refresh failed.";
  }));
  $("snakeBack").addEventListener("click", snakeLeave);
  document.querySelectorAll(".snake-controls [data-direction]").forEach((button) => {
    button.addEventListener("click", () => snakeDirection(button.dataset.direction));
  });
  window.addEventListener("keydown", (event) => {
    if (!current || current.gameType !== "snake" || $("snakeArenaGame").classList.contains("hidden")) return;
    if (event.target instanceof HTMLElement && ["INPUT", "TEXTAREA", "SELECT"].includes(event.target.tagName)) return;
    const key = event.key.toLowerCase();
    const directions = {
      arrowup: "up", w: "up", arrowleft: "left", a: "left",
      arrowdown: "down", s: "down", arrowright: "right", d: "right",
    };
    if (directions[key]) {
      event.preventDefault();
      snakeDirection(directions[key]);
    }
  });
  window.addEventListener("beforeunload", snakeCleanup);
})();
