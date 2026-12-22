import Foundation

struct WeatherLocation: Identifiable, Codable, Equatable {
    var id: String { "\(name)|\(latitude)|\(longitude)" }
    var name: String
    var country: String
    var latitude: Double
    var longitude: Double

    var displayName: String {
        country.isEmpty ? name : "\(name), \(country)"
    }
}

struct WeatherSnapshot: Codable, Equatable {
    var location: WeatherLocation
    var temperatureC: Double
    var feelsLikeC: Double
    var humidityPercent: Int
    var windKmh: Double
    var weatherCode: Int
    var updatedAt: Date

    var conditionText: String {
        switch weatherCode {
        case 0: return "Clear sky"
        case 1, 2, 3: return "Partly cloudy"
        case 45, 48: return "Foggy"
        case 51, 53, 55, 56, 57: return "Drizzle"
        case 61, 63, 65, 66, 67: return "Rain"
        case 71, 73, 75, 77: return "Snow"
        case 80, 81, 82: return "Rain showers"
        case 85, 86: return "Snow showers"
        case 95, 96, 99: return "Thunderstorm"
        default: return "Conditions \(weatherCode)"
        }
    }

    var conditionSymbol: String {
        switch weatherCode {
        case 0: return "sun.max.fill"
        case 1, 2: return "cloud.sun.fill"
        case 3: return "cloud.fill"
        case 45, 48: return "cloud.fog.fill"
        case 51...67, 80...82: return "cloud.rain.fill"
        case 71...77, 85, 86: return "cloud.snow.fill"
        case 95...99: return "cloud.bolt.rain.fill"
        default: return "cloud.fill"
        }
    }
}

/// Fetches city geocoding & live weather from Open-Meteo (free, no API key required).
@MainActor
final class WeatherClient: ObservableObject {
    @Published var searchResults: [WeatherLocation] = []
    @Published var currentWeather: WeatherSnapshot?
    @Published var isLoading: Bool = false
    @Published var errorMessage: String?

    func searchCity(_ query: String) async {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2,
              let encoded = trimmed.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "https://geocoding-api.open-meteo.com/v1/search?name=\(encoded)&count=6&language=en&format=json") else {
            return
        }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            let (data, _) = try await URLSession.shared.data(from: url)
            struct GeoResp: Decodable {
                struct Item: Decodable {
                    let name: String
                    let country: String?
                    let latitude: Double
                    let longitude: Double
                }
                let results: [Item]?
            }
            let decoded = try JSONDecoder().decode(GeoResp.self, from: data)
            searchResults = (decoded.results ?? []).map {
                WeatherLocation(name: $0.name, country: $0.country ?? "", latitude: $0.latitude, longitude: $0.longitude)
            }
            if searchResults.isEmpty { errorMessage = "No matching cities found." }
        } catch {
            errorMessage = "City search failed: \(error.localizedDescription)"
        }
    }

    func fetchWeather(for location: WeatherLocation) async -> WeatherSnapshot? {
        guard let url = URL(string: String(
            format: "https://api.open-meteo.com/v1/forecast?latitude=%.4f&longitude=%.4f&current=temperature_2m,relative_humidity_2m,apparent_temperature,weather_code,wind_speed_10m",
            location.latitude, location.longitude
        )) else { return nil }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            let (data, _) = try await URLSession.shared.data(from: url)
            struct ForecastResp: Decodable {
                struct Current: Decodable {
                    let temperature_2m: Double
                    let relative_humidity_2m: Int
                    let apparent_temperature: Double
                    let weather_code: Int
                    let wind_speed_10m: Double
                }
                let current: Current
            }
            let decoded = try JSONDecoder().decode(ForecastResp.self, from: data)
            let snap = WeatherSnapshot(
                location: location,
                temperatureC: decoded.current.temperature_2m,
                feelsLikeC: decoded.current.apparent_temperature,
                humidityPercent: decoded.current.relative_humidity_2m,
                windKmh: decoded.current.wind_speed_10m,
                weatherCode: decoded.current.weather_code,
                updatedAt: Date()
            )
            currentWeather = snap
            return snap
        } catch {
            errorMessage = "Weather fetch failed: \(error.localizedDescription)"
            return nil
        }
    }
}
