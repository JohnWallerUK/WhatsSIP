"use strict";

const navigation = document.querySelector(".top");
if (navigation && "ResizeObserver" in window) {
  new ResizeObserver(() => {
    document.documentElement.style.setProperty("--navigation-height", navigation.offsetHeight + "px");
  }).observe(navigation);
}

const whatsapp = document.getElementById("wa-status");
const sip = document.getElementById("sip-status");
const sipUsers = document.getElementById("registered-sip-users");
const accounts = new Map(Array.from(document.querySelectorAll("[data-account]"), (row) => [
  Number(row.dataset.account),
  row,
]));

function showState(element, value) {
  element.textContent = value;
  element.dataset.state = value;
}

async function refreshStatus() {
  try {
    const response = await fetch("/status", { cache: "no-store", credentials: "same-origin" });
    if (response.status === 401 || response.status === 403) {
      window.location.replace("/login");
      return;
    }
    if (response.ok) {
      const status = await response.json();
      showState(whatsapp, status.WhatsApp);
      showState(sip, status.SIP);
      if (sipUsers) {
        sipUsers.textContent = status.RegisteredSIPUsers;
        sipUsers.hidden = !status.RegisteredSIPUsers;
      }
      for (const account of status.Accounts) {
        const row = accounts.get(account.Number);
        if (!row) continue;
        row.hidden = account.Hidden;
        showState(row.querySelector(".account-state"), account.WhatsApp);
        row.querySelector(".account-name").textContent = account.Name;
        row.querySelector(".pair-status").textContent = account.Pairing;
        row.querySelectorAll('input[name="id"]').forEach((input) => { input.value = account.ID; });
        row.querySelector('form[action="/pair"] button').disabled =
          account.PairingActive || account.WhatsApp !== "Disconnected";
        row.querySelector('form[action="/pair/cancel"]').hidden = !account.CanCancelPairing;
        const recovery = row.querySelector('form[action="/account-recovery"]');
        if (recovery) {
          recovery.hidden = !account.CanRemove;
          recovery.querySelector('[value="fix"]').hidden = !account.CanFix;
        }
        const unpair = row.querySelector(".unpair-form");
        if (unpair) {
          unpair.hidden = account.WhatsApp !== "Connected";
          unpair.querySelector("button").disabled = account.PairingActive;
        }
        const sipSettings = row.querySelector(".account-sip");
        if (sipSettings) {
          sipSettings.hidden = !account.CanSetSIP;
          sipSettings.querySelector(".account-sip-status").textContent =
            account.SIPUser ? account.SIPUser + " · " + account.SIP : "Shared line";
          sipSettings.querySelector(".use-shared").hidden = !account.SIPUser;
        }
        const qrBox = row.querySelector(".qr-box");
        const qrImage = qrBox.querySelector("img");
        if (account.QR) {
          const source = "/qr?id=" + encodeURIComponent(account.ID) + "&v=" + account.QRVersion;
          if (qrImage.getAttribute("src") !== source) qrImage.setAttribute("src", source);
        } else {
          qrImage.removeAttribute("src");
        }
        qrBox.hidden = !account.QR;
      }
    }
  } catch {
    for (const row of accounts.values()) {
      row.querySelector(".pair-status").textContent = "Dashboard connection interrupted. Trying again.";
    }
  }
  window.setTimeout(refreshStatus, 3500);
}

document.addEventListener("submit", (event) => {
  if (event.target.id === "restart-form" && !window.confirm("Restart WhatsSIP? Active calls will end and you will need to sign in again.")) {
    event.preventDefault();
    return;
  }

  if (event.target.matches('form[action="/account-recovery"]')) {
    const fix = event.submitter?.value === "fix";
    const message = fix
      ? "Reset this saved link on this installation and show a new pairing code?"
      : "Remove this WhatsApp connection from this installation?";
    if (!window.confirm(message)) event.preventDefault();
  }
  if (event.target.matches(".unpair-form") && !window.confirm("Unpair this WhatsApp account? Its calls will stop forwarding until you pair it again.")) {
    event.preventDefault();
  }

  if (event.target.matches('form[action="/callers"]') && event.submitter?.value === "remove" && !window.confirm("Remove this caller from the allow list?")) {
    event.preventDefault();
  }
});
window.setTimeout(refreshStatus, 1500);

function openLinkedSection() {
  const id = window.location.hash.slice(1) || "overview";
  const section = document.getElementById(id);
  if (section instanceof HTMLDetailsElement) section.open = true;
  for (const link of document.querySelectorAll(".dashboard-sidebar a")) {
    if (link.getAttribute("href") === "#" + id) link.setAttribute("aria-current", "location");
    else link.removeAttribute("aria-current");
  }
}
document.addEventListener("click", (event) => {
  const link = event.target.closest('a[href^="#"]');
  if (!link) return;
  const section = document.getElementById(link.hash.slice(1));
  if (section instanceof HTMLDetailsElement) section.open = true;
});
window.addEventListener("hashchange", openLinkedSection);
openLinkedSection();

document.addEventListener("reset", (event) => {
  if (event.target.matches(".callers .edit")) {
    const row = event.target.closest("details");
    row.open = false;
    row.querySelector("summary").focus();
  }
});

const weekdays = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"];

function dndInput(type, caption, value) {
  const label = document.createElement("label");
  label.textContent = caption;
  const input = document.createElement("input");
  input.type = type;
  input.value = value;
  label.append(input);
  return { label, input };
}

function setupDND(form) {
  const editors = { weekly: [], calendar: [] };

  function addRow(kind, fields) {
    const row = document.createElement("fieldset");
    row.className = "dnd-row";
    const legend = document.createElement("legend");
    legend.textContent = kind === "weekly" ? "Weekly period" : "Calendar exception";
    row.append(legend);
    let selection;
    if (kind === "weekly") {
      const days = document.createElement("div");
      days.className = "dnd-days";
      selection = weekdays.map((day) => {
        const { label, input } = dndInput("checkbox", day, day);
        label.className = "inline-choice";
        input.checked = fields[0].split(",").includes(day);
        days.append(label);
        return input;
      });
      row.append(days);
    } else {
      const label = document.createElement("label");
      label.textContent = "During this period";
      selection = document.createElement("select");
      selection.append(new Option("Silence SIP calls", "quiet"), new Option("Allow calls during weekly quiet hours", "ring"));
      selection.value = fields[0];
      label.append(selection);
      row.append(label);
    }
    const times = document.createElement("div");
    times.className = "fields dnd-times";
    const type = kind === "weekly" ? "time" : "datetime-local";
    const start = dndInput(type, "Starts", fields[1]);
    const end = dndInput(type, "Ends", fields[2]);
    times.append(start.label, end.label);
    row.append(times);
    const remove = document.createElement("button");
    remove.type = "button";
    remove.className = "logout";
    remove.textContent = "Remove period";
    const editor = { row, selection, start: start.input, end: end.input };
    remove.addEventListener("click", () => {
      row.remove();
      editors[kind] = editors[kind].filter((item) => item !== editor);
      form.querySelector('[data-dnd-add="' + kind + '"]').focus();
    });
    row.append(remove);
    form.querySelector('[data-dnd-rows="' + kind + '"]').append(row);
    editors[kind].push(editor);
    return editor;
  }

  for (const kind of Object.keys(editors)) {
    const field = form.elements.namedItem(kind);
    for (const line of field.value.split("\n").map((entry) => entry.trim()).filter(Boolean)) {
      addRow(kind, line.split(/\s+/));
    }
    form.querySelector('[data-dnd-add="' + kind + '"]').addEventListener("click", () => {
      const weekly = kind === "weekly";
      const editor = addRow(kind, weekly ? ["Mon,Tue,Wed,Thu,Fri", "22:00", "07:00"] : ["quiet", "", ""]);
      editor.start.focus();
    });
  }

  form.addEventListener("submit", (event) => {
    for (const [kind, entries] of Object.entries(editors)) {
      const records = [];
      for (const editor of entries) {
        const selection = kind === "weekly"
          ? editor.selection.filter((day) => day.checked).map((day) => day.value).join(",")
          : editor.selection.value;
        if (!selection || !editor.start.value || !editor.end.value) {
          event.preventDefault();
          const control = !selection ? editor.selection[0] : !editor.start.value ? editor.start : editor.end;
          const message = !selection ? "Choose at least one weekday." : "Choose both a start and end.";
          control.setCustomValidity(message);
          control.reportValidity();
          control.setCustomValidity("");
          return;
        }
        records.push([selection, editor.start.value, editor.end.value].join(" "));
      }
      form.elements.namedItem(kind).value = records.join("\n");
    }
  });
  form.querySelector(".dnd-text-inputs").hidden = true;
  form.querySelector(".dnd-controls").hidden = false;
}

for (const form of document.querySelectorAll('form[action="/dnd"]')) setupDND(form);

function openDNDSection() {
  const id = window.location.hash.slice(1);
  if (id.startsWith("dnd-")) {
    const section = document.getElementById(id);
    if (section) section.open = true;
  }
}
window.addEventListener("hashchange", openDNDSection);
openDNDSection();
