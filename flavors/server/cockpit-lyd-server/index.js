/* global cockpit */
(() => {
  "use strict";
  const $ = (selector, root = document) => root.querySelector(selector);
  const content = $("#page-content");
  const state = { page: "overview", sockets: [], firewall: [], zones: [], interfaces: [], containers: [], userUnits: [], tailscale: "", tailscaleStatus: {}, tailManaged: new Set(), warnings: [] };
  const escapeHtml = value => String(value ?? "").replace(/[&<>"']/g, c => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]));
  const text = value => escapeHtml(value || "—");
  const run = (args, elevated = false) => cockpit.spawn(args, { err: "message", superuser: elevated ? "try" : undefined, environ: elevated && args[0] === "lyd" ? ["LYD_SERVER_MANAGER=1"] : undefined }).then(out => out.trim());
  function composeCommand(command, data = {}) {
    return cockpit.spawn(["/usr/libexec/lyd/compose-projects", command], { err: "message" })
      .input(JSON.stringify(data));
  }
  const notify = (message, kind = "success") => {
    const node = $("#notice"); node.textContent = message; node.className = `notice ${kind}`; node.hidden = false;
    window.clearTimeout(notify.timer); notify.timer = window.setTimeout(() => { node.hidden = true; }, 6500);
  };
  const section = (title, subtitle, action = "") => `<div class="page-head"><div><h1>${title}</h1><p class="subtitle">${subtitle}</p></div>${action}</div>`;
  const panel = (title, body, subtitle = "") => `<section class="panel"><div class="panel-head"><div><h2>${title}</h2>${subtitle ? `<p>${subtitle}</p>` : ""}</div></div>${body}</section>`;
  const badge = (value, kind = "neutral") => `<span class="status ${kind}"><i class="dot"></i>${text(value)}</span>`;
  const empty = (title, description) => `<div class="empty"><strong>${title}</strong>${description}</div>`;
  const table = (headers, rows, emptyMessage = "No matching items found.") => `<div class="table-wrap"><table><thead><tr>${headers.map((h, index) => h ? `<th scope="col" tabindex="0" aria-sort="none" data-sort-index="${index}">${h}</th>` : `<th scope="col" aria-label="Actions"></th>`).join("")}</tr></thead><tbody>${rows.length ? rows.join("") : `<tr><td colspan="${headers.length}">${empty("Nothing to show", emptyMessage)}</td></tr>`}</tbody></table></div>`;
  const parseLines = out => out.split(/\r?\n/).map(x => x.trim()).filter(Boolean);
  const tailServiceForPort = port => parseLines(state.tailscale).find(line => {
    const fields = line.split(/\s+/); return /^svc:[A-Za-z0-9_-]+$/.test(fields[0] || "") && Number(fields[1]) === Number(port);
  })?.split(/\s+/)[0] || "";
  const portFrom = address => { const m = String(address).match(/:(\d+)$/); return m ? Number(m[1]) : null; };
  const socketBindAddress = socket => {
    const closingBracket = socket.local.lastIndexOf("]");
    if (socket.local.startsWith("[") && closingBracket >= 0) return socket.local.slice(1, closingBracket);
    return socket.local.slice(0, socket.local.lastIndexOf(":")) || "*";
  };
  const containerLabels = container => {
    const labels = container.Labels || container.labels || {};
    const parseLabel = item => {
      const value = String(item); const split = value.indexOf("=");
      return split < 0 ? [value, ""] : [value.slice(0, split), value.slice(split + 1)];
    };
    if (Array.isArray(labels)) return Object.fromEntries(labels.map(parseLabel));
    if (typeof labels === "string") return Object.fromEntries(labels.split(",").map(parseLabel));
    return labels;
  };
  const composeProject = container => {
    const labels = containerLabels(container);
    return labels["io.podman.compose.project"] || labels["com.docker.compose.project"] || "";
  };
  const quadletUnit = container => {
    const labels = containerLabels(container);
    return labels.PODMAN_SYSTEMD_UNIT || labels["io.podman.systemd.unit"] || "";
  };
  const containerName = container => Array.isArray(container.Names) ? container.Names.join(", ") : container.Names || container.Name || container.Id || "Container";
  const containerPorts = container => Array.isArray(container.Ports) ? container.Ports.map(p => typeof p === "string" ? p : `${p.host_ip || p.HostIP || ""}:${p.host_port || p.HostPort || ""} → ${p.container_port || p.ContainerPort || ""}/${p.protocol || p.Protocol || "tcp"}`).join(", ") : container.Ports || "—";
  const containerStatus = container => container.State || container.Status || "Unknown";
  const containerPublishes = (container, socket) => {
    if (Array.isArray(container.Ports)) return container.Ports.some(port => {
      const hostPort = Number(port.host_port ?? port.HostPort);
      const protocol = String(port.protocol || port.Protocol || "tcp").toLowerCase();
      return hostPort === socket.port && protocol === socket.protocol;
    });
    return String(container.Ports || "").split(",").some(item => {
      const parts = item.trim().split("/");
      const match = parts[0].match(/(?:^|:)([0-9]+)(?:->|:)[0-9]+$/);
      return match && Number(match[1]) === socket.port && String(parts[1] || "tcp").toLowerCase() === socket.protocol;
    });
  };
  const ruleCoversSocket = (rule, socket) => {
    const [range, protocol] = rule.item.toLowerCase().split("/");
    if (protocol !== socket.protocol) return false;
    const [first, last = first] = range.split("-").map(Number);
    return socket.port >= first && socket.port <= last;
  };
  const metadata = output => {
    const map = new Map();
    for (const line of parseLines(output)) {
      const fields = line.split("\t");
      if (fields.length < 3) continue;
      // Legacy records: zone, port/protocol, description. New records: zone, port, protocol, description.
      let zone = fields[0], spec, description;
      if (fields.length >= 4) { spec = `${fields[1]}/${fields[2]}`; description = fields.slice(3).join(" "); }
      else { spec = fields[1]; description = fields.slice(2).join(" "); }
      if (!/^\d{1,5}(-\d{1,5})?\/(tcp|udp)$/i.test(spec)) continue;
      map.set(`${zone}|${spec.toLowerCase()}`, description);
    }
    return map;
  };
  const collect = async () => {
    const tasks = [
      run(["ss", "-H", "-lntuap"]).catch(() => ""),
      run(["firewall-cmd", "--get-zones"], true).catch(() => ""),
      run(["cat", "/var/lib/lyd/firewalld-ports.tsv"], true).catch(() => ""),
      run(["nmcli", "-t", "-f", "DEVICE,TYPE,STATE,CONNECTION", "device", "status"]).catch(() => ""),
      run(["ip", "-j", "address"]).catch(() => "[]"),
      run(["podman", "ps", "-a", "--format", "json"]).catch(() => "[]"),
      run(["systemctl", "--user", "list-units", "--all", "--type=service", "--no-legend", "--plain"]).catch(() => ""),
      run(["lyd", "tailscale", "serve", "list"], true).catch(() => "Tailscale is unavailable or not connected."),
      run(["tailscale", "status", "--json"], true).catch(() => "{}"),
      run(["cat", "/var/lib/lyd/tailscale-services.tsv"], true).catch(() => "")
    ];
    const [ss, zones, metadataText, nm, ip, podman, userUnits, ts, tsStatus, tailMetadata] = await Promise.all(tasks);
    state.zones = parseLines(zones);
    const descriptions = metadata(metadataText);
    state.firewall = [];
    const zoneInfo = await Promise.all(state.zones.map(async zone => {
      const [runtime, permanent, runtimeServices, permanentServices, interfaces] = await Promise.all([
        run(["firewall-cmd", `--zone=${zone}`, "--list-ports"], true).catch(() => ""),
        run(["firewall-cmd", "--permanent", `--zone=${zone}`, "--list-ports"], true).catch(() => ""),
        run(["firewall-cmd", `--zone=${zone}`, "--list-services"], true).catch(() => ""),
        run(["firewall-cmd", "--permanent", `--zone=${zone}`, "--list-services"], true).catch(() => ""),
        run(["firewall-cmd", "--permanent", `--zone=${zone}`, "--list-interfaces"], true).catch(() => "")
      ]);
      const runtimePorts = parseLines(runtime.replaceAll(" ", "\n"));
      const permanentPorts = parseLines(permanent.replaceAll(" ", "\n"));
      for (const item of new Set([...runtimePorts, ...permanentPorts])) {
        const normalized = item.toLowerCase();
        state.firewall.push({ zone, item, description: descriptions.get(`${zone}|${normalized}`) || "", managed: descriptions.has(`${zone}|${normalized}`), runtime: runtimePorts.includes(item), permanent: permanentPorts.includes(item), interfaces: interfaces || "—", source: "port" });
      }
      const runtimeServiceNames = parseLines(runtimeServices.replaceAll(" ", "\n"));
      const permanentServiceNames = parseLines(permanentServices.replaceAll(" ", "\n"));
      const serviceNames = [...new Set([...runtimeServiceNames, ...permanentServiceNames])];
      await Promise.all(serviceNames.map(async service => {
        const info = await run(["firewall-cmd", `--info-service=${service}`], true).catch(() => "");
        const portsLine = info.split(/\r?\n/).find(line => line.trim().toLowerCase().startsWith("ports:"));
        const servicePorts = (portsLine || "").trim().slice(6).trim().split(" ").filter(item => {
          const [range, protocol] = item.toLowerCase().split("/");
          return /^\d{1,5}(-\d{1,5})?$/.test(range) && ["tcp", "udp"].includes(protocol);
        });
        for (const item of servicePorts) {
          const existing = state.firewall.find(rule => rule.zone === zone && rule.item.toLowerCase() === item.toLowerCase());
          if (existing) {
            existing.description ||= service;
            existing.source = "port and service";
            existing.runtime ||= runtimeServiceNames.includes(service);
            existing.permanent ||= permanentServiceNames.includes(service);
          } else {
            state.firewall.push({ zone, item, description: service, managed: false, runtime: runtimeServiceNames.includes(service), permanent: permanentServiceNames.includes(service), interfaces: interfaces || "—", source: "service" });
          }
        }
      }));
      return { zone, services: serviceNames, interfaces: interfaces.split(" ").filter(Boolean) };
    }));
    state.zoneInfo = zoneInfo;
    state.sockets = parseLines(ss).map(line => {
      const cols = line.split(/\s+/); const protocol = cols[0]?.toLowerCase(); const local = cols[4] || ""; const port = portFrom(local);
      const process = line.match(/users:\(\((?:"([^"]+)"|([^,]+)),pid=(\d+)/);
      return { protocol, local, port, process: process?.[1] || process?.[2] || "", pid: process?.[3] || "", raw: line };
    }).filter(row => row.port);
    state.interfaces = [];
    let addresses = [];
    try { addresses = JSON.parse(ip); } catch (_) { /* iproute2 not available */ }
    const addrByName = new Map(addresses.map(item => [item.ifname, (item.addr_info || []).map(a => a.local + (a.prefixlen != null ? `/${a.prefixlen}` : ""))]));
    for (const line of parseLines(nm)) {
      const fields = line.split(":"); if (!fields[0]) continue;
      state.interfaces.push({ name: fields[0], type: fields[1] || "—", status: fields[2] || "—", connection: fields[3] || "—", addresses: addrByName.get(fields[0]) || [] });
    }
    try { const parsed = JSON.parse(podman || "[]"); state.containers = Array.isArray(parsed) ? parsed : []; } catch (_) { state.containers = []; }
    state.userUnits = parseLines(userUnits).map(line => {
      const fields = line.split(/ +/); return { name: fields[0], load: fields[1] || "—", active: fields[2] || "—", sub: fields[3] || "—", description: fields.slice(4).join(" ") };
    }).filter(unit => unit.name?.endsWith(".service"));
    state.tailscale = ts;
    try { state.tailscaleStatus = JSON.parse(tsStatus || "{}"); } catch (_) { state.tailscaleStatus = {}; }
    state.tailManaged = new Set(parseLines(tailMetadata).map(line => { const fields = line.split("\t"); return fields.length >= 2 ? `${fields[0]}|${fields[1]}` : ""; }).filter(Boolean));
    state.warnings = [];
    for (const rule of state.firewall) if (!state.sockets.some(s => ruleCoversSocket(rule, s))) state.warnings.push(`Firewall rule ${rule.item} in ${rule.zone} has no matching local listener. This does not prove the rule is unused.`);
    for (const socket of state.sockets) if (["0.0.0.0", "::", "*"].includes(socketBindAddress(socket))) state.warnings.push(`Port ${socket.port}/${socket.protocol} is listening on a wildcard address; verify intended exposure.`);
  };
  const socketsTable = rows => table(["Port", "Protocol", "Application / process", "Bind address", "Firewall", "Tailscale"], rows.map(s => {
    const rule = state.firewall.find(r => ruleCoversSocket(r, s));
    const service = tailServiceForPort(s.port);
    return `<tr><td><strong>${s.port}</strong></td><td>${text(s.protocol?.toUpperCase())}</td><td>${text(s.process || "Unknown process")}${s.pid ? ` <span class="muted">(${s.pid})</span>` : ""}</td><td>${text(s.local)}</td><td>${rule ? `${text(rule.zone)} · ${badge("Allowed", "good")}` : badge("No direct rule")}</td><td>${service ? text(service) : "—"}</td></tr>`;
  }), "No listening TCP or UDP sockets were found.");
  const card = (name, value, note, icon) => `<div class="card"><div class="card-label">${name}<span class="card-icon">${icon}</span></div><div class="card-value">${value}</div><div class="card-note">${note}</div></div>`;
  function renderOverview() {
    const running = state.containers.filter(c => /running/i.test(c.State || c.Status || "")).length;
    const activeInterfaces = state.interfaces.filter(i => /connected/i.test(i.status)).length;
    const tailServices = parseLines(state.tailscale).filter(line => /^svc:[A-Za-z0-9_-]+ /.test(line)).length;
    const tableRows = state.sockets.slice(0, 7).map(s => `<tr><td><strong>${s.port}</strong></td><td>${text(s.protocol?.toUpperCase())}</td><td>${text(s.process || "Unknown process")}</td><td>${text(s.local)}</td><td>${badge(state.firewall.some(r => ruleCoversSocket(r, s)) ? "Rule found" : "No rule")}</td></tr>`);
    const warningRows = state.warnings.slice(0, 5).map(w => `<div class="list-row"><span>${text(w)}</span>${badge("Review", "warn")}</div>`).join("");
    content.innerHTML = `${section("Server overview", "A live view of applications, network listeners and exposure on this host.", `<button class="button secondary" data-action="refresh">↻ Refresh data</button>`)}<div class="cards">${card("Running containers", running, `${state.containers.length} discovered · rootless Podman`, "▣")}${card("Listening ports", state.sockets.length, "TCP and UDP sockets", "⇄")}${card("Firewall rules", state.firewall.length, `${state.zones.length} zones discovered`, "⬡")}${card("Network interfaces", activeInterfaces, `${state.interfaces.length} devices discovered`, "⌘")}${card("Tailscale services", tailServices, "Configured Serve endpoints", "⌁")}${card("Configuration warnings", state.warnings.length, "Informational checks", "!")}</div><div class="grid-2"><div>${panel("Listening ports", table(["Port", "Protocol", "Process", "Bind address", "Firewall"], tableRows, "No sockets are listening."), "Runtime sockets with matching Firewalld rules")}${panel("Network interfaces", table(["Interface", "Type", "Addresses", "State"], state.interfaces.slice(0, 5).map(i => `<tr><td><strong>${text(i.name)}</strong></td><td>${text(i.type)}</td><td>${text(i.addresses.join(", "))}</td><td>${badge(i.status, /connected/i.test(i.status) ? "good" : "neutral")}</td></tr>`), "No NetworkManager devices were reported."))}</div><div>${panel("Configuration warnings", warningRows || empty("All clear", "No obvious exposure warnings were detected. Verify reachability separately."))}${panel("Tailscale Serve", `<pre class="pre">${text(state.tailscale)}</pre>`, "Existing CLI configuration")}</div></div>`;
  }
  function renderPorts() {
    content.innerHTML = `${section("Ports", "Compare live listening sockets with Firewalld, interface bindings and Tailscale Serve configuration.")}<div class="toolbar"><input class="input" id="port-search" placeholder="Search port, process or address" aria-label="Search ports"><select id="protocol-filter" aria-label="Filter by protocol"><option value="">All protocols</option><option value="tcp">TCP</option><option value="udp">UDP</option></select><select id="interface-filter" aria-label="Filter by interface"><option value="">All interfaces</option>${state.interfaces.map(item => `<option value="${text(item.name)}">${text(item.name)}</option>`).join("")}</select><select id="zone-port-filter" aria-label="Filter by firewall zone"><option value="">All firewall zones</option>${state.zones.map(zone => `<option value="${text(zone)}">${text(zone)}</option>`).join("")}</select><select id="container-filter" aria-label="Filter by container"><option value="">All containers</option>${state.containers.map(item => `<option value="${text(containerName(item))}">${text(containerName(item))}</option>`).join("")}</select><select id="exposure-filter" aria-label="Filter by exposure"><option value="">Any exposure</option><option value="direct">Direct firewall rule</option><option value="tailnet">Tailscale Serve backend</option><option value="none">No detected exposure</option></select></div><div id="ports-table">${socketsTable(state.sockets)}</div><div class="callout">A firewall rule with no listener may be intentional or temporarily unused. A listener with no matching rule may still be reachable through another firewall, a proxy, or a tunnel.</div>`;
  }
  function renderFirewall() {
    const rows = state.firewall.map(r => `<tr><td><strong>${text(r.item.split("/")[0])}</strong></td><td>${text((r.item.split("/")[1] || "").toUpperCase())}</td><td>${text(r.zone)}</td><td>${text(r.description || "No description")}</td><td>${text(r.interfaces || "—")}</td><td>${r.runtime ? badge("Runtime", "good") : badge("Runtime only: no", "neutral")} ${r.permanent ? badge("Permanent", "good") : badge("Permanent: no", "warn")}</td><td>${r.managed && r.source === "port" && ["public", "tailscale"].includes(r.zone) && /^\d{1,5}\/(tcp|udp)$/i.test(r.item) ? `<button class="button danger" data-action="remove-firewall" data-zone="${text(r.zone)}" data-item="${text(r.item)}">Remove</button>` : `<span class="muted">Externally managed</span>`}</td></tr>`);
    const zones = state.zoneInfo || [];
    const zoneRows = zones.map(z => `<div class="list-row"><span><strong>${text(z.zone)}</strong><small>Interfaces: ${text(z.interfaces.join(", ") || "none assigned")}</small><small>Services: ${text(z.services.join(", ") || "none")}</small></span><span>${z.services.length} services · ${z.interfaces.length} interfaces</span></div>`).join("");
    content.innerHTML = `${section("Firewall", "Firewalld is authoritative. Changes use the existing lyd CLI and are applied permanently.", `<button class="button primary" data-action="add-firewall">＋ Add rule</button>`)}<div class="callout warning">Changes to SSH, Cockpit, or a zone shared by multiple interfaces can interrupt access. Review zone assignments before removing rules.</div><div class="toolbar"><input class="input" id="firewall-search" placeholder="Search port, zone or description" aria-label="Search firewall rules"><select id="zone-filter" aria-label="Filter by zone"><option value="">All zones</option>${state.zones.map(z => `<option>${text(z)}</option>`).join("")}</select></div>${panel("Port rules", table(["Port", "Protocol", "Zone", "Description", "Interfaces", "Configuration", ""], rows, "No explicit port rules found."), "Service definitions are shown by zone below; advanced rich rules are not modified by this view.")}${panel("Zones", zoneRows || empty("No zones available", "Check that Firewalld is running."), "Interfaces in the same zone share its rules")}`;
  }
  function renderNetwork() {
    const rows = state.interfaces.map(i => `<tr><td><strong>${text(i.name)}</strong></td><td>${text(i.type)}</td><td>${text(i.addresses.join(", ") || "—")}</td><td>${text(i.connection)}</td><td>${badge(i.status, /connected/i.test(i.status) ? "good" : "neutral")}</td><td>${text(state.zoneInfo?.find(z => z.interfaces.includes(i.name))?.zone || "Unassigned")}</td></tr>`);
    content.innerHTML = `${section("Network", "Discovered NetworkManager devices and assigned addresses. Configuration editing is not enabled in this initial release.")}<div class="callout warning">Remote network reconfiguration can disconnect Cockpit. Changes should use NetworkManager checkpoints and are intentionally not offered until rollback handling is integrated.</div>${panel("Interfaces", table(["Interface", "Type", "Addresses", "Connection", "State", "Firewall zone"], rows, "NetworkManager did not return any devices."))}<div class="simple-grid">${panel("Connections", empty("Connection profiles", "Use Cockpit Networking to edit NetworkManager profiles safely."))}${panel("DNS and routing", empty("Routing overview", "Inspect routes and DNS in Cockpit Networking."))}</div>`;
  }
  function renderContainers() {
    const rows = state.containers.map(c => {
      const status = containerStatus(c);
      const deployment = composeProject(c) ? `Compose · ${composeProject(c)}` : quadletUnit(c) ? `Quadlet · ${quadletUnit(c)}` : "Rootless Podman";
      return `<tr><td><strong>${text(containerName(c))}</strong></td><td>${text(c.Image || "—")}</td><td>${badge(status, /running/i.test(status) ? "good" : "neutral")}</td><td>${text(containerPorts(c))}</td><td>${text(deployment)}</td></tr>`;
    });
    content.innerHTML = `${section("Containers", "Rootless containers discovered in your Cockpit user session.")}<div class="callout">This view queries the logged-in user’s Podman context; it does not inspect or manage root-owned containers. Use Cockpit Podman for start/stop, logs and detailed container settings.</div>${panel("Container inventory", table(["Name", "Image", "Status", "Published ports", "Deployment source"], rows, "No containers found for this user."))}`;
  }
  function renderApplications() {
    const rows = state.containers.map(c => {
      const status = containerStatus(c);
      const deployment = composeProject(c) ? `Compose · ${composeProject(c)}` : quadletUnit(c) ? `Quadlet · ${quadletUnit(c)}` : "Rootless Podman";
      return `<tr><td><strong>${text(containerName(c))}</strong><small class="muted">${text(c.Image || "Container image unavailable")}</small></td><td>${badge(status, /running/i.test(status) ? "good" : "neutral")}</td><td>${text(deployment)}</td><td>${text(containerPorts(c))}</td><td>${badge("Not configured")}</td></tr>`;
    });
    const unitRows = state.userUnits.map(unit => `<tr><td><strong>${text(unit.name.slice(0, -8))}</strong><small class="muted">${text(unit.description)}</small></td><td>${badge(unit.active, unit.active === "active" ? "good" : "neutral")}</td><td>User systemd service</td><td>—</td><td>${badge("Not configured")}</td></tr>`);
    content.innerHTML = `${section("Applications", "Discovered rootless containers and user services are shown without adopting or changing them.", `<button class="button" data-page-link="add-application">＋ Add application</button>`)}<div class="callout">Application registration and unified deployment editing are planned. Discovery does not create a second source of truth for application configuration.</div>${panel("Discovered applications and services", table(["Application / unit", "Status", "Deployment", "Ports", "Exposure metadata"], [...rows, ...unitRows], "No rootless containers or user services were discovered."))}`;
  }
  function renderCompose() {
    const projects = new Map();
    for (const container of state.containers) {
      const project = composeProject(container); if (!project) continue;
      if (!projects.has(project)) projects.set(project, []);
      projects.get(project).push(container);
    }
    const rows = [...projects.entries()].map(([name, containers]) => {
      const running = containers.filter(c => /running/i.test(containerStatus(c))).length;
      const members = containers.map(containerName).join(", ");
      const ports = containers.map(containerPorts).filter(value => value && value !== "—").join(", ");
      return `<tr><td><strong>${text(name)}</strong></td><td>${running}/${containers.length} running</td><td>${text(members)}</td><td>${text(ports || "No published ports")}</td><td>Podman Compose labels</td></tr>`;
    });
    content.innerHTML = section("Compose projects", "Create a project or discover deployments from rootless Podman labels.",
      `<a class="button primary" href="#compose-new" data-page="compose-new">New Compose project</a>`) +
      panel("Saved projects", `<div id="saved-compose" role="status">Loading…</div>`, "Private project definitions under /var/lydsrv/Pods") +
      panel("Discovered projects", table(["Project", "Containers", "Members", "Published ports", "Discovery source"], rows, "No rootless containers with Compose project labels were found."));
    const saved = $("#saved-compose");
    composeCommand("list").then(output => {
      const projects = JSON.parse(output);
      saved.innerHTML = table(["Project", ""], projects.map(name => `<tr><td>${text(name)}</td><td><button class="button" data-action="start-compose" data-name="${text(name)}">Start project</button></td></tr>`));
    }).catch(error => { saved.textContent = error.message || String(error); });
  }

  function guidedCompose(form) {
    const fields = new FormData(form);
    const image = fields.get("image").trim();
    if (!image) throw new Error("Enter a container image before generating Compose YAML.");
    const lines = ["services:", "  app:", `    image: ${JSON.stringify(image)}`];
    for (const field of ["ports", "volumes", "environment"]) {
      const entries = parseLines(fields.get(field));
      if (entries.length) lines.push(`    ${field}:`, ...entries.map(entry => `      - ${JSON.stringify(entry)}`));
    }
    if (fields.get("restart")) lines.push(`    restart: ${JSON.stringify(fields.get("restart"))}`);
    return `${lines.join("\n")}\n`;
  }

  function renderComposeNew() {
    content.innerHTML = section("New Compose project", "Save a rootless project under /var/lydsrv/Pods. Saving does not start containers or change exposure.") +
      `<form id="compose-editor" class="panel compose-editor">
        <label>Project name<input class="input" name="name" required maxlength="63" pattern="[a-z0-9][a-z0-9_\\-]*" placeholder="media-server"></label>
        <fieldset id="compose-guided">
          <legend>Guided setup</legend>
          <label>Container image<input class="input" name="image" placeholder="docker.io/library/nginx:alpine"></label>
          <label>Restart policy<select name="restart"><option value="">Default</option><option>unless-stopped</option><option>on-failure</option><option>always</option></select></label>
          <label>Published ports<textarea class="input" name="ports" rows="3" placeholder="127.0.0.1:8080:80/tcp"></textarea></label>
          <p class="muted">One mapping per line. Use 127.0.0.1 for a local Serve backend. A wildcard bind can expose a service directly, subject to host rules.</p>
          <label>Storage mounts<textarea class="input" name="volumes" rows="3" placeholder="/var/lydsrv/Config/media-server:/config"></textarea></label>
          <p class="muted">Use Config for configuration, Storage for bulk data, or the existing Media, Pictures, Fileshare and Backups paths.</p>
          <label>Container environment<textarea class="input" name="environment" rows="3" placeholder="TZ=UTC"></textarea></label>
        </fieldset>
        <button type="button" class="button" id="compose-manual">Switch to manual YAML</button>
        <label id="compose-yaml-field" hidden>compose.yml<textarea class="input" name="source" spellcheck="false" rows="14"></textarea></label>
        <label>Optional project .env<textarea class="input" name="env" spellcheck="false" rows="3" placeholder="VARIABLE=value"></textarea></label>
        <div class="toolbar"><button class="button" type="button" id="compose-preview">Review published ports</button><button class="button primary">Save project</button></div>
        <p id="compose-result" role="status"></p>
        <section id="compose-exposure"></section>
      </form>`;
    const form = $("#compose-editor");
    const yamlField = $("#compose-yaml-field");
    const result = $("#compose-result");
    const source = form.elements.source;
    $("#compose-manual").addEventListener("click", () => {
      if (!yamlField.hidden) {
        if (source.value !== source.defaultValue && !window.confirm("Switch back to the guided fields? Manual edits do not change those fields.")) return;
        yamlField.hidden = true;
        $("#compose-guided").hidden = false;
        $("#compose-manual").textContent = "Switch to manual YAML";
        return;
      }
      source.value = form.elements.image.value.trim() ? guidedCompose(form) : "services:\n";
      source.defaultValue = source.value;
      yamlField.hidden = false;
      $("#compose-guided").hidden = true;
      $("#compose-manual").textContent = "Switch to guided setup";
      source.focus();
    });

    async function review(save) {
      const buttons = form.querySelectorAll("button");
      buttons.forEach(button => { button.disabled = true; });
      const exposure = $("#compose-exposure", form);
      exposure.replaceChildren();
      result.textContent = save ? "Saving project…" : "Reading published ports…";
      try {
        const fields = new FormData(form);
        const name = fields.get("name");
        const definition = yamlField.hidden ? guidedCompose(form) : source.value;
        const response = await composeCommand(save ? "save" : "preview", { name, source: definition, env: fields.get("env") });
        const ports = JSON.parse(response);
        result.textContent = save ? `Saved /var/lydsrv/Pods/${name}/compose.yml` : "Review the host ports below, then save the project.";
        const rows = ports.map(({ port, protocol }) => {
          const actions = save ? `<button type="button" class="button" data-action="add-firewall" data-port="${port}/${protocol}">Configure Firewalld</button> ${protocol === "tcp" ? `<button type="button" class="button" data-action="add-tailservice" data-port="${port}">Configure Tailscale Serve</button>` : ""}` : "";
          return `<tr><td>${port}/${protocol}</td><td>${actions}</td></tr>`;
        });
        exposure.innerHTML = panel("Published host ports", table(["Port", ""], rows, "No literal host ports found. Variable-based and ranged mappings require manual review."), "Direct rules and Serve are separate, optional actions. For Serve, publish the HTTP backend on 127.0.0.1.");
      } catch (error) {
        result.textContent = error.message || String(error);
      } finally {
        buttons.forEach(button => { button.disabled = false; });
      }
    }
    $("#compose-preview").addEventListener("click", () => review(false));
    form.addEventListener("submit", event => { event.preventDefault(); review(true); });
  }

  function renderStorage() {
    const folders = ["Backups", "Config", "Fileshare", "Media", "Mnt", "Pictures", "Pods", "Storage"];
    content.innerHTML = section("Lyd storage folders", "Shared paths for Compose projects, application data, and mounted disks.") +
      panel("Standardized folders", `<div id="storage-paths" role="status">Resolving paths…</div>`,
        "Use Cockpit Storage to manage disks. To relocate a supported folder, run <code>lyd pods &lt;folder&gt; mv &lt;destination&gt;</code> in the Terminal.");
    const paths = $("#storage-paths");
    Promise.all(folders.map(async folder => {
      const path = `/var/lydsrv/${folder}`;
      const target = await run(["realpath", "-e", "--", path]).catch(() => "");
      return `<tr><td>${text(path)}</td><td>${text(target || "Missing or inaccessible")}</td></tr>`;
    })).then(rows => { paths.innerHTML = table(["Standard path", "Current location"], rows); });
  }

  function renderHostTools() {
    const tools = [
      ["Disks", "/storage", "Inspect drives, partitions, filesystems, and mounts."],
      ["Accounts and permissions", "/users", "Manage user accounts, access, and SSH keys."],
      ["Services", "/system/services", "Inspect, start, stop, and enable systemd units."],
      ["Logs", "/system/logs", "Filter the system journal."],
      ["Hardware", "/system/hwinfo", "Inspect CPU, memory, firmware, and hardware information."],
      ["Podman containers", "/podman", "Manage containers, pods, images, and logs."],
      ["Network configuration", "/network", "Manage NetworkManager profiles, addresses, and routes."],
      ["Image updates", "/bootc", "Check, stage, or roll back bootc deployments."],
      ["Terminal", "/system/terminal", "Open an interactive terminal as your signed-in user."],
      ["File browser", "/files", "Browse and manage files with your account permissions."],
      ["Virtual machines", "/machines", "Manage libvirt virtual machines."],
    ];
    const cards = tools.map(([label, path, description]) =>
      `<article class="card host-tool"><h2><button type="button" class="button" data-cockpit-page="${path}">${label}</button></h2><p>${description}</p></article>`
    );
    content.innerHTML = section("Host tools", "Open the existing host tools in this web session. Administrative actions keep their normal permission checks.") +
      `<div class="cards">${cards.join("")}</div>`;
  }
  function renderQuadlets() {
    const units = new Map();
    for (const container of state.containers) {
      const unit = quadletUnit(container); if (!unit) continue;
      if (!units.has(unit)) units.set(unit, []);
      units.get(unit).push(container);
    }
    const rows = [...units.entries()].map(([name, containers]) => {
      const service = state.userUnits.find(unit => unit.name === name);
      return `<tr><td><strong>${text(name)}</strong></td><td>${service ? badge(service.active, service.active === "active" ? "good" : "neutral") : badge("Unit not listed")}</td><td>${text(containers.map(containerName).join(", "))}</td><td>${text(containers.map(containerPorts).filter(value => value && value !== "—").join(", ") || "—")}</td></tr>`;
    });
    content.innerHTML = `${section("Quadlets", "Rootless containers with a Podman systemd-unit label are grouped here.")}<div class="callout">This is a read-only association based on Podman labels and the signed-in user’s systemd units. Unmanaged Quadlet files are never overwritten. Creating and editing Quadlets is not enabled.</div>${panel("Discovered Quadlets", table(["User unit", "Unit state", "Containers", "Published ports"], rows, "No rootless containers reported a Quadlet/systemd unit label."))}`;
  }
  function renderTailscale() {
    const services = parseLines(state.tailscale).filter(line => /^svc:[A-Za-z0-9_-]+\s/.test(line)).map(line => {
      const fields = line.trim().split(/\s+/); return { name: fields[0].replace(/^svc:/, ""), port: fields[1] || "", details: fields.slice(1).join(" ") };
    });
    const endpointCounts = new Map(); services.forEach(s => endpointCounts.set(s.name, (endpointCounts.get(s.name) || 0) + 1));
    const rows = services.map(s => {
      const owned = state.tailManaged.has(`${s.name}|${s.port}`) && endpointCounts.get(s.name) === 1;
      return `<tr><td><strong>svc:${text(s.name)}</strong></td><td>${text(s.details)}</td><td>${badge("Configured", "good")}</td><td>${owned ? `<button class="button danger" data-action="remove-tailservice" data-name="${text(s.name)}">Remove</button>` : `<span class="muted">Externally managed</span>`}</td></tr>`;
    });
    const self = state.tailscaleStatus.Self || {};
    const peers = Object.values(state.tailscaleStatus.Peer || {});
    const addresses = Array.isArray(self.TailscaleIPs) ? self.TailscaleIPs.join(", ") : "—";
    const peerRows = peers.map(peer => `<tr><td><strong>${text(peer.HostName || peer.DNSName || peer.ID)}</strong></td><td>${text(peer.OS || "—")}</td><td>${badge(peer.Online ? "Online" : "Offline", peer.Online ? "good" : "neutral")}</td><td>${text((peer.TailscaleIPs || []).join(", ") || "—")}</td></tr>`);
    content.innerHTML = `${section("Tailscale", "Inspect daemon connectivity and manage the existing lyd Tailscale Serve workflow.", `<button class="button primary" data-action="add-tailservice">＋ Add service</button>`)}<div class="callout warning">Direct tailnet access, named Services, Serve and Funnel are distinct. This UI does not enable Funnel, change tailnet policy, or imply tailnet-wide service authorization.</div><div class="cards">${card("Connection", self.Online ? "Connected" : "Unknown", text(self.HostName || self.DNSName || "Local node not reported"), self.Online ? "⌁" : "!")}${card("Tailnet addresses", text(addresses), "From local Tailscale status", "⌘")}${card("Peers", peers.length, `${peers.filter(peer => peer.Online).length} online`, "⇄")}</div>${panel("Peers", table(["Device", "Operating system", "State", "Tailnet addresses"], peerRows, "No peers reported, or Tailscale status is unavailable."))}${panel("Named services", table(["Service", "Backend and description", "State", ""], rows, "No lyd-managed Tailscale Serve services were found."), "The current CLI uses HTTPS on frontend port 443 to a loopback HTTP backend; availability is not health-checked.")}${panel("Live Serve configuration", `<pre class="pre">${text(state.tailscale)}</pre>`, "Includes configuration visible to the installed Tailscale CLI")}`;
  }
  function renderPlaceholder(page) {
    const info = {
      "add-application": ["Add application", "Adopt or register an existing deployment without recreating it."],
      compose: ["Compose projects", "Discover and associate existing Podman Compose projects."],
      quadlets: ["Quadlets", "Inspect user-owned systemd Quadlet definitions without overwriting unmanaged files."],
      activity: ["Activity", "Recent Server Manager changes and operational events."],
      settings: ["Settings", "Server Manager preferences and configuration." ]
    }[page] || ["Server Manager", "Select a section from the navigation."];
    content.innerHTML = `${section(info[0], info[1])}<section class="panel">${empty("Not available yet", "This workflow is not enabled in the initial Cockpit package. Existing configuration is left untouched.")}</section>`;
  }
  function render() {
    const renderers = { overview: renderOverview, ports: renderPorts, firewall: renderFirewall, network: renderNetwork, containers: renderContainers, applications: renderApplications, compose: renderCompose, "compose-new": renderComposeNew, quadlets: renderQuadlets, tailscale: renderTailscale, storage: renderStorage, "host-tools": renderHostTools };
    (renderers[state.page] || (() => renderPlaceholder(state.page)))();
    document.querySelectorAll("#navigation a").forEach(a => {
      const active = a.dataset.page === state.page || (a.dataset.page === "compose" && state.page === "compose-new");
      a.classList.toggle("active", active);
      if (active) a.setAttribute("aria-current", "page");
      else a.removeAttribute("aria-current");
    });
  }
  async function refresh() {
    const button = $("#refresh"); if (button) button.disabled = true;
    if (!content.innerHTML) content.innerHTML = `<div class="loading">Reading live server configuration…</div>`;
    try {
      await collect();
      if (!$("#compose-editor")) render();
      $("#last-updated").textContent = `Updated ${new Date().toLocaleTimeString()}`;
    }
    catch (error) { notify(error.message || String(error), "error"); }
    if (button) button.disabled = false;
  }
  function sortTable(header) {
    const tableElement = header.closest("table"); const body = tableElement?.tBodies[0]; if (!body) return;
    const column = Number(header.dataset.sortIndex); const ascending = header.getAttribute("aria-sort") !== "ascending";
    tableElement.querySelectorAll("th[data-sort-index]").forEach(item => item.setAttribute("aria-sort", "none"));
    header.setAttribute("aria-sort", ascending ? "ascending" : "descending");
    const rows = [...body.rows].map((row, index) => ({ row, index }));
    rows.sort((a, b) => {
      const left = a.row.cells[column]?.textContent.trim() || ""; const right = b.row.cells[column]?.textContent.trim() || "";
      const result = left.localeCompare(right, undefined, { numeric: true, sensitivity: "base" });
      return (ascending ? result : -result) || a.index - b.index;
    });
    body.replaceChildren(...rows.map(item => item.row));
  }
  function updatePortTable() {
    const query = $("#port-search")?.value.toLowerCase() || "";
    const proto = $("#protocol-filter")?.value || "";
    const iface = $("#interface-filter")?.value || "";
    const zone = $("#zone-port-filter")?.value || "";
    const container = $("#container-filter")?.value || "";
    const exposure = $("#exposure-filter")?.value || "";
    const selectedInterface = state.interfaces.find(item => item.name === iface);
    const filtered = state.sockets.filter(s => {
      const match = `${s.port} ${s.protocol} ${s.local} ${s.process} ${s.pid}`.toLowerCase().includes(query);
      const matchingRules = state.firewall.filter(r => ruleCoversSocket(r, s));
      const direct = matchingRules.length > 0;
      const tailnet = Boolean(tailServiceForPort(s.port));
      const bindAddress = socketBindAddress(s);
      const wildcard = ["0.0.0.0", "::", "*"].includes(bindAddress);
      const interfaceMatch = !iface || wildcard || (selectedInterface?.addresses || []).some(address => address.split("/")[0] === bindAddress);
      const zoneMatch = !zone || matchingRules.some(rule => rule.zone === zone);
      const containerMatch = !container || state.containers.some(item => containerName(item) === container && containerPublishes(item, s));
      const exposureMatch = !exposure || (exposure === "direct" && direct) || (exposure === "tailnet" && tailnet) || (exposure === "none" && !direct && !tailnet);
      return match && (!proto || s.protocol === proto) && interfaceMatch && zoneMatch && containerMatch && exposureMatch;
    });
    $("#ports-table").innerHTML = socketsTable(filtered);
  }
  function updateFirewallTable() {
    const query = $("#firewall-search")?.value.toLowerCase() || ""; const zone = $("#zone-filter")?.value || "";
    const filtered = state.firewall.filter(r => (!zone || r.zone === zone) && `${r.item} ${r.zone} ${r.description} ${r.interfaces}`.toLowerCase().includes(query));
    const node = $("#firewall-search")?.closest("#page-content"); if (!node) return;
    // Re-render rows only, preserving the controls and surrounding explanation.
    const rows = filtered.map(r => `<tr><td><strong>${text(r.item.split("/")[0])}</strong></td><td>${text((r.item.split("/")[1] || "").toUpperCase())}</td><td>${text(r.zone)}</td><td>${text(r.description || "No description")}</td><td>${text(r.interfaces || "—")}</td><td>${r.runtime ? badge("Runtime", "good") : badge("Runtime: no")} ${r.permanent ? badge("Permanent", "good") : badge("Permanent: no", "warn")}</td><td>${r.managed && r.source === "port" && ["public", "tailscale"].includes(r.zone) && /^\d{1,5}\/(tcp|udp)$/i.test(r.item) ? `<button class="button danger" data-action="remove-firewall" data-zone="${text(r.zone)}" data-item="${text(r.item)}">Remove</button>` : `<span class="muted">Externally managed</span>`}</td></tr>`);
    const body = node.querySelector(".table-wrap tbody"); if (body) body.innerHTML = filtered.length ? rows.join("") : `<tr><td colspan="7">${empty("Nothing to show", "No matching firewall rules.")}</td></tr>`;
  }
  function dialog(title, fields, onSubmit) {
    const old = $("#manager-dialog"); if (old) old.remove();
    const d = document.createElement("dialog"); d.id = "manager-dialog";
    d.innerHTML = `<form method="dialog" class="dialog-form"><div class="panel-head"><h2>${title}</h2><button class="button" value="cancel" aria-label="Close">×</button></div>${fields}<div class="dialog-actions"><button class="button" value="cancel">Cancel</button><button class="button primary" value="submit">Continue</button></div></form>`;
    document.body.append(d); const form = d.querySelector("form");
    form.addEventListener("submit", async event => { if (event.submitter?.value !== "submit") return; event.preventDefault(); const data = Object.fromEntries(new FormData(form)); await onSubmit(data, d); });
    d.addEventListener("close", () => d.remove()); d.showModal();
  }
  function openAddFirewall(port = "") {
    dialog("Add firewall rule", `<label>Network exposure<select name="zone" required><option value="" selected disabled>Choose where to allow access</option><option value="lan">LAN (public zone)</option><option value="tailscale">Tailscale zone</option><option value="both">Both zones</option></select></label><label>Port<input class="input" name="port" required placeholder="8096/tcp" pattern="[0-9]{1,5}(/[Tt][Cc][Pp]|/[Uu][Dd][Pp])?"></label><label>Description<input class="input" name="description" required maxlength="120" placeholder="Media server"></label><p class="muted">This uses the existing <code>lyd firewall add</code> command. No application is exposed until you confirm.</p>`, async (data, d) => {
      if (!/^\d{1,5}(\/(tcp|udp))?$/i.test(data.port) || !data.description.trim()) { notify("Enter a valid port and description.", "error"); return; }
      try { await run(["lyd", "firewall", "add", data.zone, data.port, data.description.trim()], true); d.close(); notify("Firewall rule added."); await refresh(); }
      catch (error) { notify(error.message || String(error), "error"); }
    });
    $("#manager-dialog input[name=port]").value = port;
  }
  function openAddTailservice(port = "") {
    dialog("Add Tailscale service", `<label>Service name<input class="input" name="name" required maxlength="63" pattern="[A-Za-z0-9][A-Za-z0-9_-]{0,62}" placeholder="media"></label><label>Local backend port<input class="input" name="port" type="number" required min="1" max="65535" placeholder="8096"></label><label>Description<input class="input" name="description" required maxlength="120" placeholder="Media server"></label><p class="muted">Uses the existing lyd command: HTTPS on service port 443 to http://127.0.0.1:&lt;port&gt;. This does not change tailnet policy or enable Funnel.</p>`, async (data, d) => {
      if (!/^[A-Za-z0-9][A-Za-z0-9_-]{0,62}$/.test(data.name) || !/^[0-9]{1,5}$/.test(data.port) || Number(data.port) < 1 || Number(data.port) > 65535 || !data.description.trim()) { notify("Enter a valid service name, backend port and description.", "error"); return; }
      try { await run(["lyd", "tailscale", "serve", "add", data.name, data.port, data.description.trim()], true); d.close(); notify(`Configured svc:${data.name}.`); await refresh(); }
      catch (error) { notify(error.message || String(error), "error"); }
    });
    $("#manager-dialog input[name=port]").value = port;
  }
  document.addEventListener("click", async event => {
    const hostTool = event.target.closest("[data-cockpit-page]");
    if (hostTool) {
      cockpit.jump(hostTool.dataset.cockpitPage);
      return;
    }
    const sortHeader = event.target.closest("th[data-sort-index]");
    if (sortHeader) { sortTable(sortHeader); return; }
    const link = event.target.closest("[data-page], [data-page-link]");
    if (link) { event.preventDefault(); location.hash = link.dataset.page || link.dataset.pageLink; return; }
    const button = event.target.closest("[data-action]"); if (!button) return;
    if (button.dataset.action === "refresh") { await refresh(); return; }
    if (button.dataset.action === "add-firewall") { openAddFirewall(button.dataset.port); return; }
    if (button.dataset.action === "add-tailservice") { openAddTailservice(button.dataset.port); return; }
    if (button.dataset.action === "start-compose") {
      const name = button.dataset.name;
      if (!window.confirm(`Start ${name} with rootless Podman? Its Compose file can publish ports and mount files.`)) return;
      button.disabled = true;
      try {
        await composeCommand("start", { name });
        notify(`Started ${name}.`);
        await refresh();
      } catch (error) {
        notify(error.message || String(error), "error");
      } finally {
        button.disabled = false;
      }
      return;
    }
    if (button.dataset.action === "remove-tailservice") {
      const name = button.dataset.name;
      if (!window.confirm(`Remove the Tailscale Serve configuration for svc:${name}? This does not change tailnet policy.`)) return;
      try { await run(["lyd", "tailscale", "serve", "remove", name], true); notify(`Removed svc:${name}.`); await refresh(); }
      catch (error) { notify(error.message || String(error), "error"); }
      return;
    }
    if (button.dataset.action === "remove-firewall") {
      const { zone, item } = button.dataset;
      const port = Number(item.split("/")[0].split("-")[0]);
      if ([22, 9090].includes(port)) { if (!window.confirm(`Port ${port} is commonly used by SSH or Cockpit. Removing this rule may interrupt administration. Remove ${item} from ${zone}? Make sure you have another access path.`)) return; }
      else if (!window.confirm(`Remove ${item} from the ${zone} zone? This may affect all interfaces assigned to that zone.`)) return;
      try { await run(["lyd", "firewall", "remove", zone === "public" ? "lan" : zone, item], true); notify(`Removed ${item} from ${zone}.`); await refresh(); }
      catch (error) { notify(error.message || String(error), "error"); }
    }
  });
  document.addEventListener("keydown", event => {
    if (event.target.matches("th[data-sort-index]") && ["Enter", " "].includes(event.key)) { event.preventDefault(); sortTable(event.target); }
  });
  document.addEventListener("input", event => { if (event.target.id === "port-search") updatePortTable(); if (event.target.id === "firewall-search") updateFirewallTable(); });
  document.addEventListener("change", event => { if (["protocol-filter", "interface-filter", "zone-port-filter", "container-filter", "exposure-filter"].includes(event.target.id)) updatePortTable(); if (event.target.id === "zone-filter") updateFirewallTable(); });
  $("#refresh").addEventListener("click", refresh);
  window.addEventListener("hashchange", () => {
    const page = location.hash.slice(1) || "overview";
    if (page === state.page) return;
    state.page = page;
    render();
  });
  const initialPage = location.hash.slice(1); if (initialPage) state.page = initialPage;
  const style = document.createElement("style"); style.textContent = `.pre{white-space:pre-wrap;overflow-wrap:anywhere;font:11px/1.6 ui-monospace,SFMono-Regular,monospace;color:var(--muted);max-height:230px;overflow:auto}.dialog-form{padding:20px;min-width:min(420px,calc(100vw - 40px));display:grid;gap:14px}.dialog-form label{display:grid;gap:6px;font-size:12px;font-weight:650}.dialog-actions{display:flex;justify-content:flex-end;gap:8px;margin-top:8px}dialog{padding:0;border:1px solid var(--line);border-radius:11px;background:var(--panel);color:var(--text);box-shadow:0 20px 70px #0005}dialog::backdrop{background:#07101db0}`; document.head.append(style);
  refresh();
})();
