"use strict";

const navigation = document.querySelector(".top");
if (navigation && "ResizeObserver" in window) {
  new ResizeObserver(() => {
    document.documentElement.style.setProperty("--navigation-height", navigation.offsetHeight + "px");
  }).observe(navigation);
}

const whatsapp = document.getElementById("wa-status");
const sip = document.getElementById("sip-status");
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

  if (event.target.matches(".unpair-form") && !window.confirm("Unpair this WhatsApp account? Its calls will stop forwarding until you pair it again.")) {
    event.preventDefault();
  }

  if (event.target.matches('form[action="/callers"]') && event.submitter?.value === "remove" && !window.confirm("Remove this caller from the allow list?")) {
    event.preventDefault();
  }
});
window.setTimeout(refreshStatus, 1500);

const passwords = document.getElementById("passwords");

function openLinkedSection() {
  if (window.location.hash === "#passwords") passwords.open = true;
}

document.querySelector('nav a[href="#passwords"]').addEventListener("click", () => {
  passwords.open = true;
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
