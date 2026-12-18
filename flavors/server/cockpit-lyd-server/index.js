/* global cockpit */
"use strict";
const checks = [
    ["Listening TCP/UDP sockets", ["ss", "-H", "-lntup"], "try"],
    ["Network interfaces and addresses", ["ip", "-brief", "address"], "none"],
    ["NetworkManager devices", ["nmcli", "device", "status"], "none"],
    ["Firewall runtime zones", ["firewall-cmd", "--list-all-zones"], "try"],
    ["Firewall permanent zones", ["firewall-cmd", "--permanent", "--list-all-zones"], "try"],
    ["Named Tailscale service records", ["cat", "/var/lib/lyd/tailscale-services.tsv"], "try"],
    ["Named port records", ["cat", "/var/lib/lyd/firewalld-ports.tsv"], "try"],
    ["Tailscale status", ["tailscale", "status"], "none"],
    ["Tailscale Serve", ["tailscale", "serve", "status"], "try"],
    ["Tailscale named services", ["tailscale", "serve", "get-config", "--all"], "try"],
    ["Rootless containers (signed-in user)", ["podman", "ps", "-a", "--format", "table {{.Names}}\t{{.Status}}\t{{.Ports}}"], "none"]
];
const inventory = document.getElementById("inventory");
const refresh = document.getElementById("refresh");
const status = document.getElementById("status");
// Cockpit expects superuser to be omitted for ordinary user commands.
function run(args, privilege) {
    const options = { err: "message", environ: ["LC_ALL=C"] };
    if (privilege !== "none") options.superuser = privilege;
    return cockpit.spawn(args, options);
}
async function load() {
    refresh.disabled = true;
    status.textContent = "Reading host configuration…";
    inventory.replaceChildren();
    try {
        await Promise.all(checks.map(async ([label, args, privilege]) => {
            const section = document.createElement("section");
            const heading = document.createElement("h2");
            const output = document.createElement("pre");
            heading.textContent = label;
            output.textContent = "Loading…";
            section.append(heading, output);
            inventory.append(section);
            try {
                const result = await run(args, privilege);
                output.textContent = result.trim() || "No entries";
            } catch (error) {
                output.textContent = "Unavailable: " + (error.message || String(error));
            }
        }));
        status.textContent = "Inventory refreshed. Unavailable sections may require administrative access or a running service.";
    } finally {
        refresh.disabled = false;
    }
}
refresh.addEventListener("click", load);
load();
