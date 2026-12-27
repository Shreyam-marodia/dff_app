"use strict";

let csrfToken = "";
let map;
let stopLayer;
let currentStops = [];

const loginPanel = document.getElementById("login-panel");
const adminPanel = document.getElementById("admin-panel");
const loginError = document.getElementById("login-error");
const adminError = document.getElementById("admin-error");
const truckCreated = document.getElementById("truck-created");

function setText(element, value) {
  element.textContent = value == null ? "" : String(value);
}

function clearError() {
  setText(adminError, "");
}

async function api(path, options = {}) {
  const headers = new Headers(options.headers || {});
  if (csrfToken) headers.set("X-CSRF-Token", csrfToken);
  if (options.body && !headers.has("Content-Type")) {
    headers.set("Content-Type", "application/json");
  }
  const response = await fetch(path, {
    ...options,
    headers,
    credentials: "same-origin",
  });
  let body = null;
  try {
    body = await response.json();
  } catch {
    body = null;
  }
  if (!response.ok) {
    const detail =
      body && typeof body.detail === "string"
        ? body.detail
        : `Request failed (${response.status})`;
    throw new Error(detail);
  }
  return body;
}

function showAdmin() {
  loginPanel.classList.add("hidden");
  adminPanel.classList.remove("hidden");
  initMap();
  loadTrucks();
}

function initMap() {
  if (map) {
    map.invalidateSize();
    return;
  }
  map = L.map("map").setView([20.5937, 78.9629], 5);
  L.tileLayer("https://{s}.tile.openstreetmap.org/{z}/{x}/{y}.png", {
    maxZoom: 19,
    attribution:
      '&copy; <a href="https://www.openstreetmap.org/copyright">OpenStreetMap</a> contributors',
  }).addTo(map);
  stopLayer = L.featureGroup().addTo(map);
  map.on("click", async (event) => {
    const deviceId = document.getElementById("stop-truck").value;
    const date = document.getElementById("stop-date").value;
    if (!deviceId || !date) {
      setText(adminError, "Choose a truck and date first.");
      return;
    }
    try {
      clearError();
      await api(`/api/admin/trucks/${encodeURIComponent(deviceId)}/stops`, {
        method: "POST",
        headers: { "X-Date": date },
        body: JSON.stringify({
          lat: event.latlng.lat,
          lon: event.latlng.lng,
          radius_m: 50,
        }),
      });
      await loadStops();
    } catch (error) {
      setText(adminError, error.message);
    }
  });
}

function selectedTruckId() {
  return document.getElementById("stop-truck").value;
}

function selectedDate() {
  return document.getElementById("stop-date").value;
}

function selectedReadingTruckId() {
  return document.getElementById("reading-truck").value;
}

function selectedReadingDate() {
  return document.getElementById("reading-date").value;
}

function todayIso() {
  const now = new Date();
  const offset = now.getTimezoneOffset() * 60000;
  return new Date(now.getTime() - offset).toISOString().slice(0, 10);
}

async function loadTrucks() {
  try {
    clearError();
    const trucks = await api("/api/admin/trucks");
    renderTruckTable(trucks);
    populateTruckSelects(trucks);
  } catch (error) {
    setText(adminError, error.message);
  }
}

function renderTruckTable(trucks) {
  const table = document.getElementById("trucks-table");
  table.replaceChildren();
  for (const truck of trucks) {
    const row = document.createElement("tr");
    const values = [
      truck.device_id,
      truck.name,
      truck.username,
      truck.account_active ? "Yes" : "No",
    ];
    for (const value of values) {
      const cell = document.createElement("td");
      setText(cell, value);
      row.appendChild(cell);
    }
    const actions = document.createElement("td");
    const deactivate = document.createElement("button");
    deactivate.type = "button";
    deactivate.className = "danger";
    setText(deactivate, "Deactivate");
    deactivate.addEventListener("click", async () => {
      if (!window.confirm(`Deactivate ${truck.device_id}?`)) return;
      try {
        await api(
          `/api/admin/trucks/${encodeURIComponent(truck.device_id)}/deactivate`,
          { method: "POST" },
        );
        await loadTrucks();
      } catch (error) {
        setText(adminError, error.message);
      }
    });
    const reset = document.createElement("button");
    reset.type = "button";
    setText(reset, "Reset password");
    reset.addEventListener("click", async () => {
      const password = window.prompt("New password (8+ characters)");
      if (!password) return;
      try {
        await api(
          `/api/admin/trucks/${encodeURIComponent(truck.device_id)}/reset-password`,
          {
            method: "POST",
            body: JSON.stringify({ password }),
          },
        );
        setText(adminError, "Password reset.");
      } catch (error) {
        setText(adminError, error.message);
      }
    });
    actions.append(deactivate, reset);
    row.appendChild(actions);
    table.appendChild(row);
  }
}

function populateTruckSelects(trucks) {
  const stopSelect = document.getElementById("stop-truck");
  const readingSelect = document.getElementById("reading-truck");
  const previousStop = stopSelect.value;
  const previousReading = readingSelect.value;
  stopSelect.replaceChildren();
  readingSelect.replaceChildren();
  for (const truck of trucks) {
    const stopOption = document.createElement("option");
    stopOption.value = truck.device_id;
    setText(stopOption, `${truck.name} (${truck.device_id})`);
    stopSelect.appendChild(stopOption);

    const readingOption = stopOption.cloneNode(true);
    readingSelect.appendChild(readingOption);
  }
  if (trucks.some((truck) => truck.device_id === previousStop)) {
    stopSelect.value = previousStop;
  }
  if (trucks.some((truck) => truck.device_id === previousReading)) {
    readingSelect.value = previousReading;
  }
}

async function loadStops() {
  const deviceId = selectedTruckId();
  const date = selectedDate();
  if (!deviceId || !date) {
    setText(adminError, "Choose a truck and date.");
    return;
  }
  try {
    clearError();
    const result = await api(
      `/api/admin/trucks/${encodeURIComponent(deviceId)}/stops`,
      { headers: { "X-Date": date } },
    );
    currentStops = result.stops;
    renderStops();
  } catch (error) {
    setText(adminError, error.message);
  }
}

function renderStops() {
  stopLayer.clearLayers();
  for (const stop of currentStops) {
    const locked = stop.status === "done";
    const marker = L.marker([stop.lat, stop.lon], {
      draggable: !locked,
    });
    const circle = L.circle([stop.lat, stop.lon], {
      radius: stop.radius_m,
      color: locked ? "#777" : "#1a73e8",
      fillOpacity: 0.12,
    });
    marker.bindPopup(createPopup(stop, marker, circle));
    marker.on("dragend", async () => {
      const location = marker.getLatLng();
      try {
        await updateStop(stop.stop_id, location.lat, location.lng, stop.radius_m);
        await loadStops();
      } catch (error) {
        setText(adminError, error.message);
        await loadStops();
      }
    });
    marker.addTo(stopLayer);
    circle.addTo(stopLayer);
  }
  if (currentStops.length) {
    map.fitBounds(stopLayer.getBounds().pad(0.2));
  }
}

function createPopup(stop, marker, circle) {
  const container = document.createElement("div");
  const title = document.createElement("strong");
  setText(title, stop.status === "done" ? "Completed stop - locked" : "Stop");
  container.appendChild(title);

  if (stop.status === "done") {
    const locked = document.createElement("p");
    setText(locked, "Completed stops cannot be moved or deleted.");
    container.appendChild(locked);
    return container;
  }

  const label = document.createElement("label");
  setText(label, "Radius (m)");
  const radiusInput = document.createElement("input");
  radiusInput.type = "number";
  radiusInput.min = "1";
  radiusInput.value = String(stop.radius_m);
  label.appendChild(radiusInput);
  container.appendChild(label);

  const actions = document.createElement("div");
  actions.className = "popup-actions";
  const save = document.createElement("button");
  save.type = "button";
  setText(save, "Save radius");
  save.addEventListener("click", async () => {
    const radius = Number(radiusInput.value);
    if (!Number.isFinite(radius) || radius <= 0) return;
    const location = marker.getLatLng();
    try {
      await updateStop(stop.stop_id, location.lat, location.lng, radius);
      circle.setRadius(radius);
      marker.closePopup();
      await loadStops();
    } catch (error) {
      setText(adminError, error.message);
    }
  });
  const remove = document.createElement("button");
  remove.type = "button";
  remove.className = "danger";
  setText(remove, "Remove");
  remove.addEventListener("click", async () => {
    if (!window.confirm("Remove this stop?")) return;
    try {
      await deleteStop(stop.stop_id);
      marker.closePopup();
      await loadStops();
    } catch (error) {
      setText(adminError, error.message);
    }
  });
  actions.append(save, remove);
  container.appendChild(actions);
  return container;
}

async function updateStop(stopId, lat, lon, radius) {
  const deviceId = selectedTruckId();
  const date = selectedDate();
  await api(
    `/api/admin/trucks/${encodeURIComponent(deviceId)}/stops/${encodeURIComponent(stopId)}`,
    {
      method: "PUT",
      headers: { "X-Date": date },
      body: JSON.stringify({ lat, lon, radius_m: radius }),
    },
  );
}

async function deleteStop(stopId) {
  const deviceId = selectedTruckId();
  const date = selectedDate();
  await api(
    `/api/admin/trucks/${encodeURIComponent(deviceId)}/stops/${encodeURIComponent(stopId)}`,
    {
      method: "DELETE",
      headers: { "X-Date": date },
    },
  );
}

async function loadReadings() {
  const deviceId = selectedReadingTruckId();
  const date = selectedReadingDate();
  if (!deviceId || !date) {
    setText(adminError, "Choose a truck and date.");
    return;
  }
  try {
    clearError();
    const result = await api(
      `/api/admin/trucks/${encodeURIComponent(deviceId)}/readings`,
      { headers: { "X-Date": date } },
    );
    renderReadings(result.readings);
  } catch (error) {
    setText(adminError, error.message);
  }
}

function renderReadings(readings) {
  const table = document.getElementById("readings-table");
  table.replaceChildren();
  for (const reading of readings) {
    const row = document.createElement("tr");
    const values = [
      formatIst(reading.ts),
      reading.stop_id,
      reading.dry_weight_kg,
      reading.wet_weight_kg,
      reading.mixed ? "Yes" : "No",
    ];
    for (const value of values) {
      const cell = document.createElement("td");
      setText(cell, value);
      row.appendChild(cell);
    }
    table.appendChild(row);
  }
}

function formatIst(timestamp) {
  return new Intl.DateTimeFormat("en-IN", {
    timeZone: "Asia/Kolkata",
    dateStyle: "medium",
    timeStyle: "medium",
  }).format(new Date(timestamp * 1000));
}

document.getElementById("login-form").addEventListener("submit", async (event) => {
  event.preventDefault();
  try {
    setText(loginError, "");
    const result = await api("/api/admin/login", {
      method: "POST",
      body: JSON.stringify({
        username: document.getElementById("login-username").value,
        password: document.getElementById("login-password").value,
      }),
    });
    csrfToken = result.csrf_token;
    showAdmin();
  } catch (error) {
    setText(loginError, error.message);
  }
});

document.getElementById("logout-button").addEventListener("click", async () => {
  try {
    await api("/api/admin/logout", { method: "POST" });
    csrfToken = "";
    adminPanel.classList.add("hidden");
    loginPanel.classList.remove("hidden");
  } catch (error) {
    setText(adminError, error.message);
  }
});

document.getElementById("add-truck-form").addEventListener("submit", async (event) => {
  event.preventDefault();
  const form = event.currentTarget;
  try {
    clearError();
    setText(truckCreated, "");
    const created = await api("/api/admin/trucks", {
      method: "POST",
      body: JSON.stringify({
        name: document.getElementById("truck-name").value,
        password: document.getElementById("truck-password").value,
      }),
    });
    form.reset();
    setText(
      truckCreated,
      `Created ${created.device_id}. Truck username: ${created.username}`,
    );
    await loadTrucks();
  } catch (error) {
    setText(adminError, error.message);
  }
});

document.getElementById("load-stops-button").addEventListener("click", loadStops);
document.getElementById("load-readings-button").addEventListener("click", loadReadings);

document.getElementById("place-search-form").addEventListener("submit", async (event) => {
  event.preventDefault();
  const query = document.getElementById("place-search").value.trim();
  if (!query) return;
  try {
    clearError();
    const response = await fetch(
      `https://nominatim.openstreetmap.org/search?format=json&limit=1&q=${encodeURIComponent(query)}`,
    );
    const results = await response.json();
    if (!Array.isArray(results) || results.length === 0) {
      setText(adminError, "Place not found.");
      return;
    }
    map.setView([Number(results[0].lat), Number(results[0].lon)], 15);
  } catch (error) {
    setText(adminError, error.message);
  }
});

document.getElementById("use-location-button").addEventListener("click", () => {
  if (!navigator.geolocation) {
    setText(adminError, "Geolocation is not available.");
    return;
  }
  navigator.geolocation.getCurrentPosition(
    (position) => {
      map.setView(
        [position.coords.latitude, position.coords.longitude],
        16,
      );
    },
    () => setText(adminError, "Could not get your location."),
  );
});

document.getElementById("stop-date").value = todayIso();
document.getElementById("reading-date").value = todayIso();
