// Screen 0 desktop: clock top left, monitors and weather top right.
function monitor(desktop, x, y, w, h, title, sensors) {
  const m = desktop.addWidget("org.kde.plasma.systemmonitor", x, y, w, h);
  m.currentConfigGroup = ["Appearance"];
  m.writeConfig("chartFace", "org.kde.ksysguard.linechart");
  m.writeConfig("title", title);
  m.currentConfigGroup = ["Sensors"];
  m.writeConfig("highPrioritySensorIds", JSON.stringify(sensors));
}

for (const desktop of desktops()) {
  if (screenGeometry(desktop.screen).width !== 2560) continue;
  for (const w of desktop.widgets()) w.remove();

  desktop.addWidget("org.kde.plasma.digitalclock", 0, 0, 176, 80);
  monitor(desktop, 1328, 0, 400, 208, "Network", ["network/all/download", "network/all/upload"]);
  monitor(desktop, 1744, 0, 400, 208, "CPU", ["cpu/all/usage", "cpu/all/averageTemperature"]);
  monitor(desktop, 1744, 208, 400, 208, "GPU", ["gpu/gpu0/usage", "gpu/gpu0/temperature"]);
  monitor(desktop, 1728, 416, 400, 192, "Memory", ["memory/physical/usedPercent"]);
  const weather = desktop.addWidget("org.kde.plasma.weather", 2160, 0, 400, 432);
  // Nearest NOAA station to Sheldon, VT.
  weather.currentConfigGroup = ["WeatherStation"];
  weather.writeConfig("provider", "noaa");
  weather.writeConfig("placeInfo", "Franklin County State Airport, VT");
  weather.writeConfig("placeDisplayName", "Sheldon, VT");
}
