// Centre screen: clock, weather, system monitors.
const columnWidth = 440;

function monitor(desktop, x, y, title, sensors) {
  const w = desktop.addWidget("org.kde.plasma.systemmonitor", x, y, columnWidth, 220);
  w.currentConfigGroup = ["Appearance"];
  w.writeConfig("chartFace", "org.kde.ksysguard.linechart");
  w.writeConfig("title", title);
  w.currentConfigGroup = ["Sensors"];
  w.writeConfig("highPrioritySensorIds", JSON.stringify(sensors));
}

for (const desktop of desktops()) {
  if (screenGeometry(desktop.screen).width !== 2560) continue;
  for (const w of desktop.widgets()) w.remove();

  const x = 2560 - columnWidth - 40;
  desktop.addWidget("org.kde.plasma.digitalclock", x, 40, columnWidth, 180);
  const weather = desktop.addWidget("org.kde.plasma.weather", x, 240, columnWidth, 160);
  // Nearest NOAA station to Sheldon, VT.
  weather.currentConfigGroup = ["WeatherStation"];
  weather.writeConfig("provider", "noaa");
  weather.writeConfig("placeInfo", "Franklin County State Airport, VT");
  weather.writeConfig("placeDisplayName", "Sheldon, VT");
  monitor(desktop, x, 420, "CPU", ["cpu/all/usage", "cpu/all/averageTemperature"]);
  monitor(desktop, x, 660, "GPU", ["gpu/gpu0/usage", "gpu/gpu0/temperature"]);
  monitor(desktop, x, 900, "Memory", ["memory/physical/usedPercent"]);
  monitor(desktop, x, 1140, "Network", ["network/all/download", "network/all/upload"]);
}
