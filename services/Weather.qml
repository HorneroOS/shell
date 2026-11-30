pragma Singleton

import qs.config
import qs.utils
import Hornero
import Quickshell
import Quickshell.Io
import QtQuick

Singleton {
    id: root

    property string city
    property string loc
    property var cc
    property list<var> forecast
    property list<var> hourlyForecast
    property string lastError: ""
    property bool loading: false
    property bool cachedOffline: false
    property bool _adoptingCache: false
    // Wall-clock ms of the last successful forecast. Opening a dashboard view
    // must not wipe a good forecast and refetch it (3 sequential HTTPS calls):
    // refreshIfStale() keeps the data on screen and refreshes in the background.
    property double lastFetchMs: 0
    readonly property int freshMs: 15 * 60 * 1000
    readonly property string cachePath: `${Paths.cache}/weather/forecast.json`

    readonly property bool locationConfigured: !!(Config.services.weatherLocation || "").trim()
    property int _requestGeneration: 0
    readonly property bool ready: locationConfigured && !!cc && forecast.length > 0
    readonly property string icon: cc ? Icons.getWeatherIcon(String(cc.weatherCode)) : "cloud-exclamation"
    readonly property string description: {
        if (!locationConfigured)
            return qsTr("Set a location");
        if (cc) {
            if (cc.weatherCode !== undefined && cc.weatherCode !== null)
                return getWeatherCondition(cc.weatherCode);
            if (cc.weatherDesc)
                return cc.weatherDesc;
        }
        if (loading)
            return qsTr("Loading…");
        if (lastError)
            return qsTr("Weather unavailable");
        return qsTr("No weather");
    }
    readonly property string temp: {
        if (!cc)
            return loading ? "…" : "--";
        return Config.services.useFahrenheit ? `${cc.tempF}°F` : `${cc.tempC}°C`;
    }
    readonly property string feelsLike: {
        if (!cc)
            return "--";
        return Config.services.useFahrenheit ? `${cc.feelsLikeF}°F` : `${cc.feelsLikeC}°C`;
    }
    readonly property int humidity: cc?.humidity ?? 0
    readonly property real windSpeed: cc?.windSpeed ?? 0
    readonly property string windUnit: Config.services.useFahrenheit ? "mph" : "km/h"
    readonly property string sunrise: cc ? Qt.formatDateTime(new Date(cc.sunrise), Config.services.useTwelveHourClock ? "h:mm A" : "h:mm") : "--:--"
    readonly property string sunset: cc ? Qt.formatDateTime(new Date(cc.sunset), Config.services.useTwelveHourClock ? "h:mm A" : "h:mm") : "--:--"

    readonly property var cachedCities: new Map()

    function formatWind(kmh: real): string {
        if (!kmh || isNaN(kmh) || kmh <= 0)
            return "";
        const val = Config.services.useFahrenheit ? Math.round(kmh * 0.621371) : Math.round(kmh);
        return `${val} ${root.windUnit}`;
    }

    // Empty location is an offline state. Opening any weather view or
    // refreshing it must never infer consent to send an IP/location.
    function reload(): void {
        _requestGeneration++;
        lastFetchMs = 0;
        const configLocation = (Config.services.weatherLocation || "").trim();
        lastError = "";
        cc = null;
        forecast = [];
        hourlyForecast = [];
        city = "";
        loc = "";
        root.cachedOffline = false;
        loading = !!configLocation;
        if (!configLocation) {
            if (typeof root._purgeCache === "function")
                root._purgeCache();
            return;
        }

        if (typeof root._loadCacheForLocation === "function")
            root._loadCacheForLocation(configLocation);

        if (configLocation.indexOf(",") !== -1 && !isNaN(parseFloat(configLocation.split(",")[0]))) {
            _setLocation(configLocation, "");
            fetchCityFromCoords(configLocation);
        } else {
            fetchCoordsFromCity(configLocation);
        }
    }

    // A cleared/changed location invalidates every outstanding callback.
    // A late city lookup must not restart requests after consent is removed.
    function request(url: string, onSuccess: var, onError: var, userAgent: var): void {
        if (!locationConfigured)
            return;
        const generation = _requestGeneration;
        const location = Config.services.weatherLocation;
        Requests.get(url, text => {
            if (generation === _requestGeneration && locationConfigured && location === Config.services.weatherLocation)
                onSuccess(text);
        }, error => {
            if (generation === _requestGeneration && locationConfigured && location === Config.services.weatherLocation)
                onError(error);
        }, userAgent || "");
    }

    function _setLocation(coords: string, cityName: string): void {
        if (cityName)
            city = cityName;
        if (loc === coords) {
            // Same coords: onLocChanged will not fire — refresh explicitly.
            fetchWeatherData();
            return;
        }
        loc = coords;
    }

    function fetchCityFromCoords(coords: string): void {
        if (cachedCities.has(coords)) {
            city = cachedCities.get(coords);
            return;
        }

        const unknownCity = typeof qsTr === "function" ? qsTr("Unknown City") : "Unknown City";
        const [lat, lon] = coords.split(",");
        // Identify the application as required by the Nominatim usage policy.
        const url = `https://nominatim.openstreetmap.org/reverse?lat=${lat}&lon=${lon}&format=geocodejson`;
        request(url, text => {
            try {
                const geo = JSON.parse(text).features?.[0]?.properties?.geocoding;
                if (geo) {
                    const geoCity = geo.type === "city" ? geo.name : (geo.city || geo.name || geo.state);
                    city = geoCity || unknownCity;
                } else {
                    city = unknownCity;
                }
                cachedCities.set(coords, city);
            } catch (e) {
                city = unknownCity;
                cachedCities.set(coords, city);
            }
        }, err => {
            console.warn("Weather: reverse geocode failed", err);
            city = city || unknownCity;
            cachedCities.set(coords, city);
        }, "HorneroOS Shell (https://github.com/HorneroOS/shell; https://horneroos.com)");
    }

    function fetchCoordsFromCity(cityName: string): void {
        const langSource = typeof Language !== "undefined" && Language.uiLocale ? Language.uiLocale : "en";
        const geoLang = encodeURIComponent(String(langSource).split("_")[0] || "en");
        const url = `https://geocoding-api.open-meteo.com/v1/search?name=${encodeURIComponent(cityName)}&count=1&language=${geoLang}&format=json`;

        request(url, text => {
            try {
                const json = JSON.parse(text);
                if (json.results && json.results.length > 0) {
                    const result = json.results[0];
                    city = result.name;
                    _setLocation(`${result.latitude},${result.longitude}`, result.name);
                } else {
                    loading = false;
                    lastError = qsTr("Location not found");
                    console.warn("Weather: no geocoding results for", cityName);
                }
            } catch (e) {
                loading = false;
                lastError = qsTr("Location lookup failed");
            }
        }, err => {
            loading = false;
            lastError = qsTr("Location lookup failed");
            console.warn("Weather: city geocode failed", err);
        });
    }

    // Open-view entry point: no-op while the forecast is fresh; background
    // refresh (data stays visible) when stale; full reload only when there is
    // nothing to show yet.
    function refreshIfStale(): void {
        if (!locationConfigured)
            return;
        if (ready && !cachedOffline && lastFetchMs > 0 && Date.now() - lastFetchMs < freshMs)
            return;
        if (ready && loc) {
            fetchWeatherData();
            return;
        }
        if (!loading)
            reload();
    }

    function fetchWeatherData(): void {
        const url = getWeatherUrl();
        if (url === "") {
            loading = false;
            return;
        }

        loading = true;
        request(url, text => {
            try {
                const json = JSON.parse(text);
                if (!json.current || !json.daily) {
                    loading = false;
                    lastError = qsTr("Invalid weather response");
                    return;
                }

                cc = {
                    weatherCode: json.current.weather_code,
                    weatherDesc: getWeatherCondition(json.current.weather_code),
                    tempC: Math.round(json.current.temperature_2m),
                    tempF: Math.round(toFahrenheit(json.current.temperature_2m)),
                    feelsLikeC: Math.round(json.current.apparent_temperature),
                    feelsLikeF: Math.round(toFahrenheit(json.current.apparent_temperature)),
                    humidity: json.current.relative_humidity_2m,
                    windSpeed: json.current.wind_speed_10m,
                    isDay: json.current.is_day,
                    sunrise: json.daily.sunrise[0],
                    sunset: json.daily.sunset[0]
                };

                const forecastList = [];
                for (let i = 0; i < json.daily.time.length; i++)
                    forecastList.push({
                        date: json.daily.time[i],
                        maxTempC: Math.round(json.daily.temperature_2m_max[i]),
                        maxTempF: Math.round(toFahrenheit(json.daily.temperature_2m_max[i])),
                        minTempC: Math.round(json.daily.temperature_2m_min[i]),
                        minTempF: Math.round(toFahrenheit(json.daily.temperature_2m_min[i])),
                        weatherCode: json.daily.weather_code[i],
                        icon: Icons.getWeatherIcon(String(json.daily.weather_code[i]))
                    });
                forecast = forecastList;

                const hourlyList = [];
                const now = new Date();
                for (let i = 0; i < json.hourly.time.length; i++) {
                    const time = new Date(json.hourly.time[i]);
                    if (time < now)
                        continue;

                    hourlyList.push({
                        timestamp: json.hourly.time[i],
                        hour: time.getHours(),
                        tempC: Math.round(json.hourly.temperature_2m[i]),
                        tempF: Math.round(toFahrenheit(json.hourly.temperature_2m[i])),
                        windSpeed: json.hourly.wind_speed_10m ? json.hourly.wind_speed_10m[i] : null,
                        precipProb: json.hourly.precipitation_probability ? json.hourly.precipitation_probability[i] : null,
                        weatherCode: json.hourly.weather_code[i],
                        icon: Icons.getWeatherIcon(String(json.hourly.weather_code[i]))
                    });
                }
                hourlyForecast = hourlyList;
                lastError = "";
                lastFetchMs = Date.now();
                root.cachedOffline = false;
                loading = false;
                root._persistCache((Config.services.weatherLocation || "").trim());
            } catch (e) {
                loading = false;
                lastError = qsTr("Weather parse failed");
                console.warn("Weather: parse failed", e);
            }
        }, err => {
            loading = false;
            lastError = qsTr("Weather request failed");
            console.warn("Weather: forecast request failed", err);
        });
    }

    function toFahrenheit(celcius: real): real {
        return celcius * 9 / 5 + 32;
    }

    function getWeatherUrl(): string {
        if (!loc || loc.indexOf(",") === -1)
            return "";

        const [lat, lon] = loc.split(",");
        const baseUrl = "https://api.open-meteo.com/v1/forecast";
        const params = ["latitude=" + lat, "longitude=" + lon, "hourly=weather_code,temperature_2m,wind_speed_10m,precipitation_probability", "daily=weather_code,temperature_2m_max,temperature_2m_min,sunrise,sunset", "current=temperature_2m,relative_humidity_2m,apparent_temperature,is_day,weather_code,wind_speed_10m", "timezone=auto", "forecast_days=7"];

        return baseUrl + "?" + params.join("&");
    }

    function getWeatherCondition(code: var): string {
        const key = String(code);
        const conditions = {
            "0": qsTr("Clear"),
            "1": qsTr("Clear"),
            "2": qsTr("Partly cloudy"),
            "3": qsTr("Overcast"),
            "45": qsTr("Fog"),
            "48": qsTr("Fog"),
            "51": qsTr("Drizzle"),
            "53": qsTr("Drizzle"),
            "55": qsTr("Drizzle"),
            "56": qsTr("Freezing drizzle"),
            "57": qsTr("Freezing drizzle"),
            "61": qsTr("Light rain"),
            "63": qsTr("Rain"),
            "65": qsTr("Heavy rain"),
            "66": qsTr("Light rain"),
            "67": qsTr("Heavy rain"),
            "71": qsTr("Light snow"),
            "73": qsTr("Snow"),
            "75": qsTr("Heavy snow"),
            "77": qsTr("Snow"),
            "80": qsTr("Light rain"),
            "81": qsTr("Rain"),
            "82": qsTr("Heavy rain"),
            "85": qsTr("Light snow showers"),
            "86": qsTr("Heavy snow showers"),
            "95": qsTr("Thunderstorm"),
            "96": qsTr("Thunderstorm with hail"),
            "99": qsTr("Thunderstorm with hail")
        };
        return conditions[key] || qsTr("Unknown");
    }

    function _purgeCache(): void {
        cacheWriteProc.hasPending = false;
        cacheWriteProc.pendingPayload = "";
        cachePurgeProc.running = true;
    }

    function _loadCacheForLocation(locationKey: string): void {
        if (!locationKey)
            return;
        cacheFile.reload();
    }

    function _persistCache(locationKey: string): void {
        if (!locationKey || !root.locationConfigured || !root.cc || root.forecast.length === 0)
            return;
        const payload = JSON.stringify({
            locationKey: locationKey,
            loc: root.loc,
            city: root.city,
            cc: root.cc,
            forecast: Array.from(root.forecast),
            hourlyForecast: Array.from(root.hourlyForecast),
            fetchedMs: root.lastFetchMs
        });
        cacheWriteProc.writeJson(payload);
    }

    FileView {
        id: cacheFile

        path: root.cachePath
        watchChanges: false
        onLoaded: {
            if (!root.locationConfigured)
                return;
            try {
                const parsed = JSON.parse(text());
                const configLocation = (Config.services.weatherLocation || "").trim();
                if (!parsed || parsed.locationKey !== configLocation)
                    return;
                if (root.ready && !root.cachedOffline && root.lastFetchMs > 0)
                    return;
                if (parsed.city && !root.city)
                    root.city = String(parsed.city);
                if (parsed.cc)
                    root.cc = parsed.cc;
                if (Array.isArray(parsed.forecast))
                    root.forecast = parsed.forecast;
                if (Array.isArray(parsed.hourlyForecast))
                    root.hourlyForecast = parsed.hourlyForecast;
                if (parsed.loc && !root.loc) {
                    root._adoptingCache = true;
                    root.loc = String(parsed.loc);
                    root._adoptingCache = false;
                }
                if (typeof parsed.fetchedMs === "number")
                    root.lastFetchMs = parsed.fetchedMs;
                if (root.cc && root.forecast.length > 0)
                    root.cachedOffline = true;
            } catch (e) {
                console.warn("Weather: cache parse failed", e);
            }
        }
        onLoadFailed: {}
    }

    Process {
        id: cacheWriteProc

        property string sending: ""
        property string pendingPayload: ""
        property bool hasPending: false

        function writeJson(jsonText: string): void {
            if (cacheWriteProc.running) {
                cacheWriteProc.pendingPayload = jsonText;
                cacheWriteProc.hasPending = true;
                return;
            }
            cacheWriteProc.sending = jsonText;
            cacheWriteProc.command = [
                "sh", "-c",
                'dir="$(dirname "$1")" && mkdir -p "$dir" && tmp="$(mktemp "$dir/.forecast.XXXXXX")" && cat > "$tmp" && mv -f "$tmp" "$2"',
                "--",
                root.cachePath,
                root.cachePath
            ];
            cacheWriteProc.stdinEnabled = true;
            cacheWriteProc.running = true;
        }

        running: false
        stdinEnabled: true
        onStarted: {
            cacheWriteProc.write(cacheWriteProc.sending);
            cacheWriteProc.sending = "";
            cacheWriteProc.stdinEnabled = false;
        }
        onExited: {
            if (!root.locationConfigured) {
                cacheWriteProc.hasPending = false;
                cacheWriteProc.pendingPayload = "";
                cachePurgeProc.running = true;
                return;
            }
            if (cacheWriteProc.hasPending) {
                const next = cacheWriteProc.pendingPayload;
                cacheWriteProc.pendingPayload = "";
                cacheWriteProc.hasPending = false;
                cacheWriteProc.writeJson(next);
            }
        }
    }

    Process {
        id: cachePurgeProc

        command: ["rm", "-f", root.cachePath]
    }

    onLocChanged: if (!root._adoptingCache) fetchWeatherData()

    Connections {
        target: Config.services
        function onWeatherLocationChanged(): void {
            root.reload();
        }
    }

    Timer {
        interval: 3600000
        running: root.locationConfigured
        repeat: true
        onTriggered: root.refreshIfStale()
    }

    Component.onCompleted: reload()
}
