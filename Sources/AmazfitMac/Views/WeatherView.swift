import SwiftUI

struct WeatherView: View {
    @EnvironmentObject private var bluetooth: BluetoothManager
    @EnvironmentObject private var healthStore: HealthStore
    @StateObject private var weatherClient = WeatherClient()

    @State private var cityQuery: String = ""

    private var unlocked: Bool { bluetooth.zeppAuthState == .authenticated }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Weather")
                            .font(.title2.weight(.bold))
                        Text("Live forecast preview via Open-Meteo & default location push to watch (0x000E)")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if let saved = healthStore.archive.savedWeatherLocation {
                        StatusPill(text: saved.displayName, color: .cyan, icon: "location.fill")
                    }
                }

                DashboardCard(tint: .cyan) {
                    VStack(alignment: .leading, spacing: 14) {
                        Label("Search & Set Default Watch Location", systemImage: "magnifyingglass")
                            .font(.headline)
                            .foregroundStyle(.cyan)

                        HStack(spacing: 10) {
                            TextField("Search city (e.g. Bengaluru, London, Tokyo)…", text: $cityQuery)
                                .textFieldStyle(.roundedBorder)
                                .onSubmit {
                                    Task { await weatherClient.searchCity(cityQuery) }
                                }
                            Button("Search") {
                                Task { await weatherClient.searchCity(cityQuery) }
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(.cyan)
                            .disabled(cityQuery.trimmingCharacters(in: .whitespaces).count < 2 || weatherClient.isLoading)
                        }

                        if weatherClient.isLoading {
                            ProgressView().controlSize(.small)
                        }
                        if let err = weatherClient.errorMessage {
                            Text(err).font(.caption).foregroundStyle(.red)
                        }

                        if !weatherClient.searchResults.isEmpty {
                            ForEach(weatherClient.searchResults) { loc in
                                HStack {
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(loc.displayName).font(.subheadline.weight(.medium))
                                        Text(String(format: "%.4f, %.4f", loc.latitude, loc.longitude))
                                            .font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Button("Preview") {
                                        Task { _ = await weatherClient.fetchWeather(for: loc) }
                                    }
                                    .controlSize(.small)
                                    Button("Push to Watch") {
                                        bluetooth.pushWeatherLocationToWatch(loc)
                                        Task { _ = await weatherClient.fetchWeather(for: loc) }
                                    }
                                    .buttonStyle(.borderedProminent)
                                    .tint(.cyan)
                                    .controlSize(.small)
                                    .disabled(!unlocked)
                                }
                                .padding(9)
                                .background(.quaternary.opacity(0.28), in: RoundedRectangle(cornerRadius: 8))
                            }
                        }
                    }
                }

                if let w = weatherClient.currentWeather {
                    DashboardCard(tint: .cyan) {
                        HStack(spacing: 20) {
                            Image(systemName: w.conditionSymbol)
                                .font(.system(size: 46))
                                .foregroundStyle(.cyan)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(w.location.displayName)
                                    .font(.title3.weight(.semibold))
                                HStack(alignment: .firstTextBaseline, spacing: 8) {
                                    Text(String(format: "%.1f°C", w.temperatureC))
                                        .font(.system(size: 36, weight: .bold, design: .rounded))
                                        .monospacedDigit()
                                    Text(w.conditionText)
                                        .font(.subheadline)
                                        .foregroundStyle(.secondary)
                                }
                                Text("Feels like \(String(format: "%.1f°C", w.feelsLikeC)) · Humidity \(w.humidityPercent)% · Wind \(String(format: "%.0f km/h", w.windKmh))")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            VStack(spacing: 8) {
                                Button("Push to Watch") {
                                    bluetooth.pushWeatherLocationToWatch(w.location)
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(.cyan)
                                .disabled(!unlocked)
                                Button("Refresh") {
                                    Task { _ = await weatherClient.fetchWeather(for: w.location) }
                                }
                                .controlSize(.small)
                            }
                        }
                    }
                }

                DashboardCard {
                    Text("Zepp OS watches use the pushed location (`0x000E`) as their default city. Live multi-day forecast updates on the watch face itself require a paired companion HTTP bridge.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(24)
        }
        .task {
            if let saved = healthStore.archive.savedWeatherLocation, weatherClient.currentWeather == nil {
                _ = await weatherClient.fetchWeather(for: saved)
            }
        }
    }
}
