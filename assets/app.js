(function () {
  "use strict";

  var NS = "http://www.w3.org/2000/svg";
  // Subscription plans to compare against (USD / month). DEFAULT_PLAN is what
  // visitors see first; a viewer's own choice is remembered in their browser.
  var PLANS = {
    pro:   { name: "Pro", fee: 20 },
    max5:  { name: "Max 5x", fee: 100 },
    max20: { name: "Max 20x", fee: 200 },
  };
  var DEFAULT_PLAN = "max5";
  var savedPlan = localStorage.getItem("plan");
  var state = { data: null, range: "30", plan: PLANS[savedPlan] ? savedPlan : DEFAULT_PLAN };
  var $ = function (id) { return document.getElementById(id); };

  // ---------- formatting ----------
  function usd(v, digits) {
    if (digits == null) digits = v >= 1000 ? 0 : 2;
    return "$" + v.toLocaleString("en-US", { minimumFractionDigits: digits, maximumFractionDigits: digits });
  }
  function compact(v) {
    var a = Math.abs(v);
    if (a >= 1e9) return (v / 1e9).toFixed(2) + "B";
    if (a >= 1e6) return (v / 1e6).toFixed(1) + "M";
    if (a >= 1e3) return (v / 1e3).toFixed(1) + "K";
    return String(Math.round(v));
  }
  function modelName(id) {
    var m = id.replace(/^claude-/, "").replace(/-(\d{8})$/, "").split("-");
    var fam = m.shift();
    return fam.charAt(0).toUpperCase() + fam.slice(1) + " " + m.join(".");
  }
  function el(tag, attrs, parent) {
    var n = document.createElementNS(NS, tag);
    for (var k in attrs) n.setAttribute(k, attrs[k]);
    if (parent) parent.appendChild(n);
    return n;
  }
  function esc(s) {
    return String(s).replace(/[&<>"]/g, function (c) { return { "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" }[c]; });
  }

  // Animate a number into place the first time it is shown.
  var reduceMotion = window.matchMedia("(prefers-reduced-motion: reduce)").matches;
  function countUp(node, value, fmt) {
    var prev = node._v;
    node._v = value;
    if (reduceMotion || prev === value) { node.textContent = fmt(value); return; }
    var from = prev == null ? 0 : prev, t0 = performance.now(), dur = prev == null ? 1400 : 500;
    cancelAnimationFrame(node._raf);
    (function step(now) {
      var k = Math.min(1, (now - t0) / dur);
      var e = 1 - Math.pow(1 - k, 4);
      node.textContent = fmt(from + (value - from) * e);
      if (k < 1) node._raf = requestAnimationFrame(step);
    })(t0);
  }

  // Ranks by projected API-equivalent spend for the month.
  var RANKS = [
    [3000, "🐉", "Leviathan", "Anthropic should name a data center after you"],
    [1000, "🐋", "Whale", "The tokens come to you"],
    [400, "💎", "Token Tycoon", "Burns cache like it's kindling"],
    [150, "🎩", "High Roller", "Comfortably ahead of the fee"],
    [50, "💼", "Respectable", "Getting your money's worth"],
    [0, "🪙", "Pocket Change", "The vault is mostly empty"],
  ];
  // Things the all-time burn could have bought (USD, rough).
  var BUYS = [
    ["🧋", "Bubble teas", 4],
    ["☕", "Lattes", 5.5],
    ["🍔", "Burgers", 14],
    ["🥂", "Champagne bottles", 65],
    ["🍣", "Omakase dinners", 180],
    ["🎧", "AirPods Pro", 249],
  ];

  // ---------- dates (in the exporter's timezone) ----------
  function offsetMinutes(z) { // "+0800" -> 480
    var m = /^([+-])(\d\d)(\d\d)$/.exec(z || "+0000");
    return (m[1] === "-" ? -1 : 1) * (parseInt(m[2], 10) * 60 + parseInt(m[3], 10));
  }
  function ymd(d) { return d.toISOString().slice(0, 10); }
  function todayKey() {
    var off = offsetMinutes(state.data.utc_offset);
    return ymd(new Date(Date.now() + off * 60000));
  }
  function addDays(key, n) {
    var d = new Date(key + "T00:00:00Z");
    d.setUTCDate(d.getUTCDate() + n);
    return ymd(d);
  }

  // ---------- data helpers ----------
  var COMPONENTS = [
    ["cost_cache_read", "Cache read"],
    ["cost_cache_write", "Cache write"],
    ["cost_output", "Output"],
    ["cost_input", "Input"],
  ];
  function dayMap() {
    var m = {};
    state.data.days.forEach(function (d) { m[d.date] = d; });
    return m;
  }
  function rangeDays() {
    var map = dayMap();
    var end = todayKey();
    var start;
    if (state.range === "all") start = state.data.days.length ? state.data.days[0].date : end;
    else start = addDays(end, -(parseInt(state.range, 10) - 1));
    var out = [];
    for (var k = start; k <= end; k = addDays(k, 1)) out.push(map[k] || { date: k, cost: 0, requests: 0, by_model: {} });
    return out;
  }
  function sum(days, field) {
    return days.reduce(function (a, d) { return a + (d[field] || 0); }, 0);
  }
  function modelOrder() {
    // Stable color per model: ordered by all-time cost, fixed for the page lifetime.
    if (state.models) return state.models;
    var tot = {};
    state.data.days.forEach(function (d) {
      for (var m in d.by_model) tot[m] = (tot[m] || 0) + d.by_model[m].cost;
    });
    var list = Object.keys(tot).sort(function (a, b) { return tot[b] - tot[a]; });
    state.models = list;
    state.colors = {};
    list.forEach(function (m, i) { state.colors[m] = i < 7 ? "var(--series-" + (i + 1) + ")" : "var(--text-secondary)"; });
    return list;
  }

  // ---------- tooltip ----------
  var tip = $("tip");
  function showTip(html, evt) {
    tip.innerHTML = html;
    tip.hidden = false;
    var x = evt.clientX + 14, y = evt.clientY + 14;
    var r = tip.getBoundingClientRect();
    if (x + r.width > window.innerWidth - 8) x = evt.clientX - r.width - 14;
    if (y + r.height > window.innerHeight - 8) y = evt.clientY - r.height - 14;
    tip.style.left = x + "px";
    tip.style.top = y + "px";
  }
  function hideTip() { tip.hidden = true; }

  // ---------- bar chart ----------
  function niceMax(v) {
    if (v <= 0) return 1;
    var p = Math.pow(10, Math.floor(Math.log10(v)));
    var n = v / p;
    return (n <= 1 ? 1 : n <= 2 ? 2 : n <= 2.5 ? 2.5 : n <= 5 ? 5 : 10) * p;
  }

  // series: [{key, color}], rows: [{label, sub, values:{key: v}, tip: html}]
  function barChart(host, rows, series, opts) {
    host.innerHTML = "";
    var W = host.clientWidth || 600, H = opts.height || 240;
    var m = { t: 8, r: 4, b: 24, l: 48 };
    var iw = W - m.l - m.r, ih = H - m.t - m.b;
    var totals = rows.map(function (r) { return series.reduce(function (a, s) { return a + (r.values[s.key] || 0); }, 0); });
    var max = niceMax(Math.max.apply(null, totals.concat([0])));
    if (!totals.some(function (t) { return t > 0; })) {
      host.innerHTML = '<div class="empty">No usage in this period</div>';
      return;
    }
    var svg = el("svg", { viewBox: "0 0 " + W + " " + H, role: "img", "aria-label": opts.label });
    var y = function (v) { return m.t + ih - (v / max) * ih; };

    for (var i = 0; i <= 4; i++) {
      var v = (max / 4) * i, yy = y(v);
      if (i > 0) el("line", { x1: m.l, x2: W - m.r, y1: yy, y2: yy, class: "gridline" }, svg);
      var t = el("text", { x: m.l - 8, y: yy + 4, "text-anchor": "end" }, svg);
      t.textContent = opts.fmtAxis(v);
    }

    var step = iw / rows.length;
    var bw = Math.max(2, Math.min(28, step - 2));
    var every = opts.every || Math.ceil(rows.length / Math.max(1, Math.floor(iw / 44)));
    var groups = [];

    rows.forEach(function (r, idx) {
      var cx = m.l + step * idx + step / 2;
      var g = el("g", {}, svg);
      groups.push(g);
      var acc = 0;
      var visible = series.filter(function (s) { return (r.values[s.key] || 0) > 0; });
      visible.forEach(function (s, si) {
        var val = r.values[s.key];
        var top = y(acc + val), bot = y(acc);
        var h = bot - top;
        var isTop = si === visible.length - 1;
        // 2px surface gap between stacked segments
        var gap = si > 0 ? 2 : 0;
        if (h - gap <= 0) { acc += val; return; }
        var path = roundedTop(cx - bw / 2, top, bw, h - gap, isTop ? Math.min(4, bw / 2, h - gap) : 0);
        el("path", { d: path, fill: s.color }, g);
        acc += val;
      });
      if ((rows.length - 1 - idx) % every === 0) {
        var lt = el("text", { x: cx, y: H - 6, "text-anchor": "middle" }, svg);
        lt.textContent = r.label;
      }
    });

    el("line", { x1: m.l, x2: W - m.r, y1: y(0) + 0.5, y2: y(0) + 0.5, class: "baseline" }, svg);

    // Hit targets wider than the marks.
    rows.forEach(function (r, idx) {
      var hit = el("rect", { x: m.l + step * idx, y: m.t, width: step, height: ih, class: "hit" }, svg);
      hit.addEventListener("mousemove", function (e) {
        groups.forEach(function (g, gi) { g.setAttribute("class", gi === idx ? "" : "dim"); });
        showTip(r.tip, e);
      });
      hit.addEventListener("mouseleave", function () {
        groups.forEach(function (g) { g.setAttribute("class", ""); });
        hideTip();
      });
    });
    host.appendChild(svg);
  }

  function roundedTop(x, y, w, h, r) {
    if (r <= 0) return "M" + x + "," + (y + h) + "V" + y + "H" + (x + w) + "V" + (y + h) + "Z";
    return "M" + x + "," + (y + h) +
      "V" + (y + r) + "Q" + x + "," + y + " " + (x + r) + "," + y +
      "H" + (x + w - r) + "Q" + (x + w) + "," + y + " " + (x + w) + "," + (y + r) +
      "V" + (y + h) + "Z";
  }

  // ---------- render ----------
  function render() {
    var data = state.data;
    var models = modelOrder();
    var map = dayMap();
    var today = todayKey();
    var t = map[today] || { cost: 0, requests: 0, output: 0, cache_read: 0, cache_write: 0 };
    var y = map[addDays(today, -1)];

    $("updated").textContent = "Updated " + new Date(data.generated_at).toLocaleString("en-US", {
      month: "short", day: "numeric", hour: "2-digit", minute: "2-digit"
    }) + " · data in UTC" + data.utc_offset.slice(0, 3) + ":" + data.utc_offset.slice(3);

    countUp($("today-cost"), t.cost || 0, function (v) { return usd(v); });
    var tokensToday = (t.input || 0) + (t.output || 0) + (t.cache_read || 0) + (t.cache_write || 0);
    $("today-tokens").textContent = compact(tokensToday);
    var off = offsetMinutes(data.utc_offset);
    var nowLocal = new Date(Date.now() + off * 60000);
    var hoursSoFar = Math.max(1, nowLocal.getUTCHours() + nowLocal.getUTCMinutes() / 60);
    $("burn-rate").textContent = usd((t.cost || 0) / hoursSoFar);
    $("today-req").textContent = (t.requests || 0).toLocaleString("en-US");
    $("today-out").textContent = compact(t.output || 0);
    $("today-read").textContent = compact(t.cache_read || 0);
    $("today-write").textContent = compact(t.cache_write || 0);
    if (y && y.cost > 0) {
      var diff = t.cost - y.cost;
      $("today-delta").innerHTML = '<span class="' + (diff >= 0 ? "up" : "down") + '">' +
        (diff >= 0 ? "▲ " : "▼ ") + usd(Math.abs(diff)) + "</span> " + (diff >= 0 ? "more" : "less") + " than yesterday (" + usd(y.cost) + ")";
    } else {
      $("today-delta").textContent = "";
    }

    var last7 = [];
    for (var i = 0; i < 7; i++) last7.push(map[addDays(today, -i)] || {});
    $("k-7").textContent = usd(sum(last7, "cost"));
    var month = today.slice(0, 7);
    $("k-month").textContent = usd(sum(data.days.filter(function (d) { return d.date.slice(0, 7) === month; }), "cost"));
    var allTime = sum(data.days, "cost");
    countUp($("k-all"), allTime, function (v) { return usd(v); });

    // rank from this month's projection
    var dom = parseInt(today.slice(8, 10), 10);
    var dim = new Date(Date.UTC(+today.slice(0, 4), +today.slice(5, 7), 0)).getUTCDate();
    var projected = sum(data.days.filter(function (d) { return d.date.slice(0, 7) === month; }), "cost") / dom * dim;
    var rank = RANKS.filter(function (r) { return projected >= r[0]; })[0];
    $("rank-icon").textContent = rank[1];
    $("rank-name").textContent = rank[2];
    $("rank-sub").textContent = rank[3] + " · on pace for " + usd(projected, 0) + " this month";

    // splurge list
    $("buys").innerHTML = BUYS.map(function (b) {
      var n = allTime / b[2];
      return '<div class="buy" title="' + esc(usd(b[2])) + ' each"><span class="buy-emoji">' + b[0] +
        '</span><span class="buy-num">' + (n >= 10 ? Math.floor(n).toLocaleString("en-US") : n.toFixed(1)) +
        '</span><span class="buy-name">' + esc(b[1]) + "</span></div>";
    }).join("");

    startCoins(t.cost || 0);

    var days = rangeDays();
    $("k-avg").textContent = usd(sum(days, "cost") / Math.max(1, days.length));

    renderPlan(map, today);

    // legend
    var used = models.filter(function (mo) { return days.some(function (d) { return d.by_model[mo]; }); });
    $("legend").innerHTML = used.map(function (mo) {
      return '<span><i style="background:' + state.colors[mo] + '"></i>' + esc(modelName(mo)) + "</span>";
    }).join("");

    // daily chart
    var series = models.map(function (mo) { return { key: mo, color: state.colors[mo] }; });
    barChart($("daily-chart"), days.map(function (d) {
      var vals = {};
      for (var mo in d.by_model) vals[mo] = d.by_model[mo].cost;
      var dt = new Date(d.date + "T00:00:00Z");
      var rowsHtml = models.filter(function (mo) { return vals[mo]; }).map(function (mo) {
        return '<div class="r"><span><i style="background:' + state.colors[mo] + '"></i>' + esc(modelName(mo)) +
          "</span><span>" + usd(vals[mo]) + "</span></div>";
      }).join("");
      return {
        label: dt.toLocaleDateString("en-US", { month: "short", day: "numeric", timeZone: "UTC" }),
        values: vals,
        tip: "<b>" + dt.toLocaleDateString("en-US", { weekday: "short", month: "short", day: "numeric", timeZone: "UTC" }) + "</b>" +
          rowsHtml + '<div class="r t"><span>Total</span><span>' + usd(d.cost || 0) + "</span></div>" +
          '<div class="r"><span>Requests</span><span>' + (d.requests || 0).toLocaleString("en-US") + "</span></div>",
      };
    }), series, { label: "Daily cost by model", fmtAxis: function (v) { return usd(v, 0); }, height: 260 });

    // hourly chart (single series)
    var hours = (data.hourly && data.hourly[today]) || new Array(24).fill(0);
    barChart($("hourly-chart"), hours.map(function (v, h) {
      var lbl = (h < 10 ? "0" : "") + h + ":00";
      return { label: h % 3 === 0 ? String(h) : "", values: { c: v }, tip: "<b>" + lbl + "</b>" + '<div class="r"><span>Cost</span><span>' + usd(v) + "</span></div>" };
    }), [{ key: "c", color: "var(--series-1)" }], { every: 1, label: "Today's cost by hour", fmtAxis: function (v) { return usd(v, v < 10 ? 1 : 0); }, height: 200 });

    // cost mix
    var total = sum(days, "cost");
    $("mix").innerHTML = COMPONENTS.map(function (c) {
      var v = sum(days, c[0]);
      var pct = total > 0 ? (v / total) * 100 : 0;
      return '<div class="mix-row"><span class="name">' + c[1] + '</span><div class="bar"><div style="width:' +
        pct.toFixed(1) + '%"></div></div><span class="val">' + usd(v) + " · " + pct.toFixed(0) + "%</span></div>";
    }).join("") + '<p class="mix-note">' + compact(sum(days, "cache_read")) + " cache-read tokens vs " +
      compact(sum(days, "input")) + " uncached input tokens in this range.</p>";

    // model table
    var rows = models.map(function (mo) {
      var r = { requests: 0, input: 0, output: 0, cache_write: 0, cache_read: 0, cost: 0 };
      days.forEach(function (d) {
        var b = d.by_model[mo];
        if (b) for (var k in r) r[k] += b[k] || 0;
      });
      r.model = mo;
      return r;
    }).filter(function (r) { return r.requests > 0; });
    var tot = { requests: 0, input: 0, output: 0, cache_write: 0, cache_read: 0, cost: 0 };
    rows.forEach(function (r) { for (var k in tot) tot[k] += r[k]; });
    function cells(r) {
      return "<td>" + r.requests.toLocaleString("en-US") + "</td><td>" + compact(r.input) + "</td><td>" + compact(r.output) +
        "</td><td>" + compact(r.cache_write) + "</td><td>" + compact(r.cache_read) + "</td><td>" + usd(r.cost) + "</td>";
    }
    $("model-table").innerHTML =
      "<thead><tr><th>Model</th><th>Requests</th><th>Input</th><th>Output</th><th>Cache write</th><th>Cache read</th><th>Cost</th></tr></thead><tbody>" +
      rows.map(function (r) {
        return '<tr><td><span class="sw" style="background:' + state.colors[r.model] + '"></span>' + esc(modelName(r.model)) + "</td>" + cells(r) + "</tr>";
      }).join("") + "</tbody><tfoot><tr><td>Total</td>" + cells(tot) + "</tr></tfoot>";
  }

  // ---------- subscription comparison ----------
  function renderPlan(map, today) {
    var plan = PLANS[state.plan];
    var fee = plan.fee;
    document.querySelectorAll("#plan-seg button").forEach(function (b) {
      b.classList.toggle("on", b.getAttribute("data-plan") === state.plan);
    });

    var month = today.slice(0, 7);
    var y = parseInt(month.slice(0, 4), 10), mo = parseInt(month.slice(5, 7), 10);
    var daysInMonth = new Date(Date.UTC(y, mo, 0)).getUTCDate();
    var dayOfMonth = parseInt(today.slice(8, 10), 10);

    var mtd = 0, evenDay = null;
    for (var dnum = 1; dnum <= dayOfMonth; dnum++) {
      var key = month + "-" + (dnum < 10 ? "0" : "") + dnum;
      mtd += map[key] ? map[key].cost : 0;
      if (evenDay === null && mtd >= fee) evenDay = key;
    }
    var projected = (mtd / dayOfMonth) * daysInMonth;
    var ratio = mtd / fee;

    countUp($("plan-ratio"), ratio, function (v) { return v.toFixed(1) + "\u00d7"; });
    $("plan-ratio-sub").innerHTML = ratio >= 1
      ? "API-equivalent value of your " + esc(plan.name) + " fee · <span class=\"down\">" + usd(mtd - fee) + " of free tokens so far</span>"
      : "API-equivalent value of your " + esc(plan.name) + " fee · " + usd(fee - mtd) + " to break even";
    $("plan-mtd").textContent = usd(mtd);
    $("plan-fee").textContent = usd(fee, 0);
    $("plan-proj").textContent = usd(projected, 0) + " (" + (projected / fee).toFixed(1) + "\u00d7)";
    $("plan-even").textContent = evenDay
      ? new Date(evenDay + "T00:00:00Z").toLocaleDateString("en-US", { month: "short", day: "numeric", timeZone: "UTC" })
      : "Not yet";

    var scale = Math.max(projected, fee, mtd) * 1.05 || 1;
    $("plan-fill").style.width = (mtd / scale * 100).toFixed(2) + "%";
    $("plan-projbar").style.width = (projected / scale * 100).toFixed(2) + "%";
    $("plan-mark").style.left = (fee / scale * 100).toFixed(2) + "%";

    // Month-by-month history.
    var months = {};
    state.data.days.forEach(function (d) {
      var k = d.date.slice(0, 7);
      months[k] = (months[k] || 0) + d.cost;
    });
    var keys = Object.keys(months).sort().reverse();
    var firstDate = state.data.days.length ? state.data.days[0].date : today;
    var firstMonth = firstDate.slice(0, 7), firstDay = firstDate.slice(8, 10);
    $("plan-table").innerHTML =
      "<thead><tr><th>Month</th><th>API-equivalent</th><th>" + esc(plan.name) + " fee</th><th>Value \u00d7</th><th>Difference</th></tr></thead><tbody>" +
      keys.map(function (k) {
        var v = months[k];
        var label = new Date(k + "-01T00:00:00Z").toLocaleDateString("en-US", { month: "short", year: "numeric", timeZone: "UTC" });
        if (k === month) label += " (so far)";
        else if (k === firstMonth && firstDay !== "01") label += " (from day " + parseInt(firstDay, 10) + ")";
        return "<tr><td>" + label + "</td><td>" + usd(v) + "</td><td>" + usd(fee, 0) + "</td><td>" +
          (v / fee).toFixed(1) + "\u00d7</td><td>" + (v >= fee ? "+" : "\u2212") + usd(Math.abs(v - fee)) + "</td></tr>";
      }).join("") + "</tbody>";
  }

  // ---------- coin rain (hero background) ----------
  var coins = { started: false, list: [], target: 0 };
  function startCoins(todayCost) {
    // More money burned today, more coins. Capped to stay calm.
    coins.target = Math.round(Math.min(70, 8 + todayCost / 2));
    if (coins.started || reduceMotion) return;
    coins.started = true;
    var cv = $("coins"), ctx = cv.getContext("2d");
    var dpr = Math.min(2, window.devicePixelRatio || 1);
    function size() {
      cv.width = cv.clientWidth * dpr;
      cv.height = cv.clientHeight * dpr;
    }
    size();
    window.addEventListener("resize", size);
    function spawn(randomY) {
      return {
        x: Math.random() * cv.width,
        y: randomY ? Math.random() * cv.height : -20 * dpr,
        r: (4 + Math.random() * 7) * dpr,
        vy: (0.25 + Math.random() * 0.6) * dpr,
        vx: (Math.random() - 0.5) * 0.15 * dpr,
        spin: Math.random() * Math.PI * 2,
        vs: 0.02 + Math.random() * 0.04,
      };
    }
    function frame() {
      while (coins.list.length < coins.target) coins.list.push(spawn(coins.list.length < coins.target));
      ctx.clearRect(0, 0, cv.width, cv.height);
      var light = document.documentElement.getAttribute("data-theme") === "light";
      coins.list.forEach(function (c, i) {
        c.y += c.vy; c.x += c.vx; c.spin += c.vs;
        if (c.y - c.r > cv.height) coins.list[i] = spawn(false);
        var w = Math.abs(Math.cos(c.spin)) * c.r; // fake 3D flip
        var g = ctx.createLinearGradient(c.x - c.r, c.y - c.r, c.x + c.r, c.y + c.r);
        g.addColorStop(0, light ? "#f0cf74" : "#fff1b8");
        g.addColorStop(0.5, light ? "#c99a2e" : "#e8c25a");
        g.addColorStop(1, light ? "#8a6216" : "#9a6d1e");
        ctx.beginPath();
        ctx.ellipse(c.x, c.y, Math.max(0.8, w), c.r, 0, 0, Math.PI * 2);
        ctx.fillStyle = g;
        ctx.fill();
        if (w > c.r * 0.5) {
          ctx.fillStyle = "rgba(90,60,10,.55)";
          ctx.font = "bold " + Math.round(c.r * 1.1) + "px Georgia, serif";
          ctx.textAlign = "center"; ctx.textBaseline = "middle";
          ctx.fillText("$", c.x, c.y + c.r * 0.05);
        }
      });
      requestAnimationFrame(frame);
    }
    requestAnimationFrame(frame);
  }

  // ---------- controls ----------
  document.querySelectorAll("#plan-seg button").forEach(function (b) {
    b.addEventListener("click", function () {
      state.plan = b.getAttribute("data-plan");
      localStorage.setItem("plan", state.plan);
      if (state.data) render();
    });
  });
  document.querySelectorAll("[data-range]").forEach(function (b) {
    b.addEventListener("click", function () {
      document.querySelectorAll("[data-range]").forEach(function (x) { x.classList.toggle("on", x === b); });
      state.range = b.getAttribute("data-range");
      render();
    });
  });
  $("theme").addEventListener("click", function () {
    var root = document.documentElement;
    var cur = root.getAttribute("data-theme") || "dark";
    var next = cur === "dark" ? "light" : "dark";
    root.setAttribute("data-theme", next);
    localStorage.setItem("theme", next);
  });
  var resizeTimer;
  window.addEventListener("resize", function () {
    clearTimeout(resizeTimer);
    resizeTimer = setTimeout(function () { if (state.data) render(); }, 150);
  });

  fetch("data/usage.json", { cache: "no-store" })
    .then(function (r) { if (!r.ok) throw new Error(r.status); return r.json(); })
    .then(function (d) { state.data = d; render(); })
    .catch(function () {
      $("updated").textContent = "No data yet: run scripts/export_usage.py";
    });
})();
