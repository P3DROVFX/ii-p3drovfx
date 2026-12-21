.pragma library

// Pure weather domain logic: Open-Meteo & OpenWeather normalization, daily aggregation,
// unit conversions, AQI pollutant indexing, Beaufort scale, Magnus dew point, sun math,
// icon mapping, local timezone formatting, and slippy-map tile projection.
// Zero QML imports, zero state, QV4-safe (no ??=, ||=, &&=).

var POLLUTANT_THRESHOLDS = {
    so2: [20, 80, 250, 350],
    no2: [40, 70, 150, 200],
    pm10: [20, 50, 100, 200],
    pm2_5: [10, 25, 50, 75],
    o3: [60, 100, 140, 180],
    co: [4400, 9400, 12400, 15400]
};

var POLLUTANT_META = [
    { code: "pm2_5", symbol: "PM2.5", name: "Fine particles", indexed: true },
    { code: "pm10",  symbol: "PM10",  name: "Coarse particles", indexed: true },
    { code: "o3",    symbol: "O₃",    name: "Ozone", indexed: true },
    { code: "no2",   symbol: "NO₂",   name: "Nitrogen dioxide", indexed: true },
    { code: "so2",   symbol: "SO₂",   name: "Sulphur dioxide", indexed: true },
    { code: "co",    symbol: "CO",    name: "Carbon monoxide", indexed: true },
    { code: "no",    symbol: "NO",    name: "Nitric oxide", indexed: false },
    { code: "nh3",   symbol: "NH₃",   name: "Ammonia", indexed: false }
];

var AQI_LABELS = ["Unknown", "Good", "Fair", "Moderate", "Poor", "Very poor"];
var COMPASS_8 = ["N", "NE", "E", "SE", "S", "SW", "W", "NW"];
var WEEKDAYS_SHORT = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"];
var MONTHS_SHORT = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"];

function clamp(v, lo, hi) {
    return v < lo ? lo : (v > hi ? hi : v);
}

function capitalize(str) {
    var s = String(str || "").trim();
    if (s.length === 0) return "";
    return s.charAt(0).toUpperCase() + s.slice(1);
}

function pad2(n) {
    var v = Math.floor(Math.abs(n));
    return v < 10 ? ("0" + v) : String(v);
}

// ── Timezone helpers (always place-local using UTC accessors) ───────────────

function localParts(dtSec, tzSec) {
    var d = new Date((Number(dtSec || 0) + Number(tzSec || 0)) * 1000);
    return {
        y: d.getUTCFullYear(),
        m: d.getUTCMonth() + 1,
        d: d.getUTCDate(),
        hh: d.getUTCHours(),
        mm: d.getUTCMinutes(),
        weekday: d.getUTCDay()
    };
}

function localDateKey(dtSec, tzSec) {
    var p = localParts(dtSec, tzSec);
    return p.y + "-" + pad2(p.m) + "-" + pad2(p.d);
}

function fmtHour(dtSec, tzSec) {
    var p = localParts(dtSec, tzSec);
    return pad2(p.hh) + ":" + pad2(p.mm);
}

function fmtShortDate(dtSec, tzSec) {
    var p = localParts(dtSec, tzSec);
    return p.d + " " + MONTHS_SHORT[p.m - 1];
}

function weekdayShort(dtSec, tzSec) {
    var p = localParts(dtSec, tzSec);
    return WEEKDAYS_SHORT[p.weekday];
}

function fmtDuration(minutes) {
    var m = Math.max(0, Math.round(Number(minutes || 0)));
    var h = Math.floor(m / 60);
    var rem = m % 60;
    if (h <= 0) return rem + " m";
    return h + " h " + pad2(rem);
}

function isNight(dtSec, sunriseSec, sunsetSec) {
    var dt = Number(dtSec || 0);
    var sr = Number(sunriseSec || 0);
    var ss = Number(sunsetSec || 0);
    if (sr <= 0 || ss <= 0) return false;
    return dt < sr || dt >= ss;
}

function daylight(sunriseSec, sunsetSec) {
    var sr = Number(sunriseSec || 0);
    var ss = Number(sunsetSec || 0);
    if (ss <= sr) return 0;
    return Math.round((ss - sr) / 60);
}

function untilSunset(nowSec, sunsetSec) {
    var diff = Number(sunsetSec || 0) - Number(nowSec || 0);
    if (diff <= 0) return 0;
    return Math.round(diff / 60);
}

function untilNextSunEvent(nowSec, sunriseSec, sunsetSec) {
    var now = Number(nowSec || 0);
    var sr = Number(sunriseSec || 0);
    var ss = Number(sunsetSec || 0);
    if (sr <= 0 || ss <= 0) return { kind: "sunset", minutes: 0 };
    if (now >= sr && now < ss) {
        return { kind: "sunset", minutes: Math.round((ss - now) / 60) };
    }
    if (now < sr) {
        return { kind: "sunrise", minutes: Math.round((sr - now) / 60) };
    }
    var nextSr = sr + 86400;
    return { kind: "sunrise", minutes: Math.round((nextSr - now) / 60) };
}

function sunProgress(nowSec, sunriseSec, sunsetSec) {
    var now = Number(nowSec || 0);
    var sr = Number(sunriseSec || 0);
    var ss = Number(sunsetSec || 0);
    if (ss <= sr) return 0;
    if (now <= sr || now >= ss) return 0;
    return clamp((now - sr) / (ss - sr), 0, 1);
}

// ── Icons & Weather code mapping ────────────────────────────────────────────

function iconFor(owmId, night) {
    var id = Number(owmId || 800);
    var isN = Boolean(night);
    if (id >= 200 && id <= 232) return "thunderstorm";
    if ((id >= 300 && id <= 321) || (id >= 500 && id <= 504) || (id >= 520 && id <= 531)) return "rainy";
    if (id === 511 || (id >= 611 && id <= 616)) return "weather_mix";
    if ((id >= 600 && id <= 602) || (id >= 620 && id <= 622)) return "weather_snowy";
    if (id >= 701 && id <= 762) return "foggy";
    if (id === 771 || id === 781) return "tornado";
    if (id === 800) return isN ? "clear_night" : "clear_day";
    if (id === 801 || id === 802) return isN ? "partly_cloudy_night" : "partly_cloudy_day";
    if (id === 803 || id === 804) return "cloud";
    return isN ? "clear_night" : "clear_day";
}

// Map WMO weather code (Open-Meteo) to closest OpenWeather id so iconFor works uniformly
function wmoToOwmId(wmo) {
    var c = Number(wmo);
    if (c === 0) return 800;
    if (c === 1) return 801;
    if (c === 2) return 802;
    if (c === 3) return 804;
    if (c === 45 || c === 48) return 741;
    if (c === 51 || c === 53 || c === 55) return 300;
    if (c === 56 || c === 57) return 511;
    if (c === 61) return 500;
    if (c === 63) return 501;
    if (c === 65) return 502;
    if (c === 66 || c === 67) return 511;
    if (c === 71 || c === 73 || c === 75 || c === 77) return 601;
    if (c === 80 || c === 81 || c === 82) return 521;
    if (c === 85 || c === 86) return 621;
    if (c === 95) return 211;
    if (c === 96 || c === 99) return 202;
    return 800;
}

function wmoDescription(wmo, lang) {
    var c = Number(wmo);
    var pt = String(lang || "").toLowerCase().indexOf("pt") === 0;
    var mapEn = {
        0: "Clear sky",
        1: "Mainly clear",
        2: "Partly cloudy",
        3: "Overcast",
        45: "Fog",
        48: "Depositing rime fog",
        51: "Light drizzle",
        53: "Moderate drizzle",
        55: "Dense drizzle",
        56: "Freezing drizzle",
        57: "Dense freezing drizzle",
        61: "Light rain",
        63: "Moderate rain",
        65: "Heavy rain",
        66: "Freezing rain",
        67: "Heavy freezing rain",
        71: "Light snow",
        73: "Moderate snow",
        75: "Heavy snow",
        77: "Snow grains",
        80: "Light rain showers",
        81: "Moderate rain showers",
        82: "Heavy rain showers",
        85: "Light snow showers",
        86: "Heavy snow showers",
        95: "Thunderstorm",
        96: "Thunderstorm with hail",
        99: "Severe thunderstorm"
    };
    var mapPt = {
        0: "Céu limpo",
        1: "Predominantemente limpo",
        2: "Parcialmente nublado",
        3: "Nublado",
        45: "Nevoeiro",
        48: "Nevoeiro com geada",
        51: "Garoa leve",
        53: "Garoa moderada",
        55: "Garoa intensa",
        56: "Garoa congelante",
        57: "Garoa congelante intensa",
        61: "Chuva leve",
        63: "Chuva moderada",
        65: "Chuva forte",
        66: "Chuva congelante",
        67: "Chuva congelante forte",
        71: "Neve leve",
        73: "Neve moderada",
        75: "Neve forte",
        77: "Grãos de neve",
        80: "Pancadas leves",
        81: "Pancadas moderadas",
        82: "Pancadas fortes",
        85: "Pancadas de neve leves",
        86: "Pancadas de neve fortes",
        95: "Trovoada",
        96: "Trovoada com granizo",
        99: "Trovoada severa"
    };
    var dict = pt ? mapPt : mapEn;
    if (dict[c] !== undefined) return dict[c];
    return pt ? "Desconhecido" : "Unknown";
}

function owmLangFor(shellLocale) {
    var loc = String(shellLocale || "").trim();
    var map = {
        "pt_BR": "pt_br",
        "en_US": "en",
        "es_MX": "es",
        "de_DE": "de",
        "fr_FR": "fr",
        "it_IT": "it",
        "ja_JP": "ja",
        "ru_RU": "ru",
        "id_ID": "id",
        "he_HE": "he"
    };
    if (map[loc]) return map[loc];
    var prefix = loc.split("_")[0].toLowerCase();
    if (prefix === "pt") return "pt_br";
    if (prefix.length === 2) return prefix;
    return "en";
}

// ── Physical formulas & descriptors ─────────────────────────────────────────

function dewPoint(tempC, rh) {
    var t = Number(tempC);
    var h = clamp(Number(rh), 1, 100);
    var a = 17.62;
    var b = 243.12;
    var gamma = Math.log(h / 100.0) + (a * t) / (b + t);
    return (b * gamma) / (a - gamma);
}

function beaufort(speedMs) {
    var kmh = Math.max(0, Number(speedMs || 0) * 3.6);
    if (kmh < 1) return { force: 0, label: "Calm" };
    if (kmh < 6) return { force: 1, label: "Light air" };
    if (kmh < 12) return { force: 2, label: "Light breeze" };
    if (kmh < 20) return { force: 3, label: "Gentle breeze" };
    if (kmh < 29) return { force: 4, label: "Moderate breeze" };
    if (kmh < 39) return { force: 5, label: "Fresh breeze" };
    if (kmh < 50) return { force: 6, label: "Strong breeze" };
    if (kmh < 62) return { force: 7, label: "Near gale" };
    return { force: 8, label: "Gale" };
}

function compassLabel(deg) {
    var d = ((Number(deg || 0) % 360) + 360) % 360;
    return COMPASS_8[Math.round(d / 45) % 8];
}

function windArrowRotation(deg) {
    return ((Number(deg || 0) + 180) % 360 + 360) % 360;
}

function pollutantIndex(code, value) {
    if (value === null || value === undefined || isNaN(Number(value))) return 0;
    var limits = POLLUTANT_THRESHOLDS[code];
    if (!limits) return 0;
    var v = Number(value);
    if (v < limits[0]) return 1;
    if (v < limits[1]) return 2;
    if (v < limits[2]) return 3;
    if (v < limits[3]) return 4;
    return 5;
}

function aqiLabel(aqi) {
    var idx = clamp(Math.round(Number(aqi || 0)), 0, 5);
    return AQI_LABELS[idx];
}

function eaqiToOwmAqi(eaqi) {
    var v = Number(eaqi);
    if (isNaN(v)) return 1;
    if (v < 20) return 1;
    if (v < 40) return 2;
    if (v < 60) return 3;
    if (v < 80) return 4;
    return 5;
}

function dominantPollutants(comps) {
    if (!comps) return [];
    var maxIdx = 0;
    var scored = [];
    for (var i = 0; i < POLLUTANT_META.length; i++) {
        var meta = POLLUTANT_META[i];
        if (!meta.indexed) continue;
        var val = comps[meta.code];
        var idx = pollutantIndex(meta.code, val);
        if (idx > maxIdx) maxIdx = idx;
        if (idx > 0) scored.push({ symbol: meta.symbol, idx: idx });
    }
    if (maxIdx === 0) return [];
    var out = [];
    for (var j = 0; j < scored.length; j++) {
        if (scored[j].idx === maxIdx) out.push(scored[j].symbol);
    }
    return out;
}

function humidityWord(rh) {
    var h = Number(rh || 0);
    if (h < 30) return "Dry";
    if (h < 60) return "Comfortable";
    if (h < 75) return "Humid";
    return "Very humid";
}

function pressureWord(hpa) {
    var p = Number(hpa || 1013);
    if (p < 1005) return "Low · unsettled";
    if (p > 1020) return "High · settled";
    return "Normal";
}

function visibilityLevel(meters) {
    if (meters === null || meters === undefined || isNaN(Number(meters))) return 0;
    var m = Number(meters);
    if (m < 1000) return 1;
    if (m < 4000) return 2;
    if (m < 8000) return 3;
    return 4;
}

function visibilityWord(meters) {
    var lvl = visibilityLevel(meters);
    if (lvl === 1) return "Foggy";
    if (lvl === 2) return "Hazy";
    if (lvl === 3) return "Good";
    if (lvl === 4) return "Clear";
    return "—";
}

function feelsNote(tempC, feelsC) {
    var diff = Number(feelsC) - Number(tempC);
    if (diff >= 2) return "Feels warmer";
    if (diff <= -2) return "Feels cooler";
    return "Similar to actual";
}

// ── Unit conversions & formatters ───────────────────────────────────────────

function convertTemp(c, unit) {
    var v = Number(c);
    if (unit === "F") return v * 9.0 / 5.0 + 32.0;
    return v;
}

function convertWind(ms, unit) {
    var v = Number(ms || 0);
    if (unit === "ms") return v;
    if (unit === "mph") return v * 2.23693629;
    return v * 3.6; // kmh default
}

function convertPressure(hpa, unit) {
    var v = Number(hpa || 0);
    if (unit === "mmhg") return v * 0.75006168;
    if (unit === "inhg") return v * 0.02952998;
    return v; // hpa default
}

function fmtTemp(c, unit, withUnit) {
    if (c === null || c === undefined || isNaN(Number(c))) return "—";
    var v = Math.round(convertTemp(c, unit));
    return v + "°" + (withUnit ? (unit === "F" ? "F" : "C") : "");
}

function windUnitLabel(unit) {
    if (unit === "ms") return "m/s";
    if (unit === "mph") return "mph";
    return "km/h";
}

function pressureUnitLabel(unit) {
    if (unit === "mmhg") return "mmHg";
    if (unit === "inhg") return "inHg";
    return "hPa";
}

function fmtWind(ms, unit, withUnit) {
    if (ms === null || ms === undefined || isNaN(Number(ms))) return "—";
    var v = convertWind(ms, unit);
    var num = (unit === "ms") ? v.toFixed(1) : String(Math.round(v));
    if (withUnit === false) return num;
    return num + " " + windUnitLabel(unit);
}

function fmtPressure(hpa, unit, withUnit) {
    if (hpa === null || hpa === undefined || isNaN(Number(hpa))) return "—";
    var v = convertPressure(hpa, unit);
    var num = (unit === "inhg") ? v.toFixed(2) : String(Math.round(v));
    if (withUnit === false) return num;
    return num + " " + pressureUnitLabel(unit);
}

function fmtVisibility(meters, windUnit) {
    if (meters === null || meters === undefined || isNaN(Number(meters))) return "—";
    var m = Number(meters);
    if (windUnit === "mph") {
        var mi = m / 1609.344;
        return (mi >= 6 ? String(Math.round(mi)) : mi.toFixed(1)) + " mi";
    }
    var km = m / 1000.0;
    return (km >= 10 ? "10" : (km >= 1 ? km.toFixed(1) : String(Math.round(m)) + " m")).replace(/\.0$/, "") + (km >= 1 ? " km" : "");
}

// ── Daily aggregation ───────────────────────────────────────────────────────

function aggregateDays(steps, tzSec) {
    if (!steps || steps.length === 0) return [];
    var groups = {};
    var order = [];
    for (var i = 0; i < steps.length; i++) {
        var s = steps[i];
        var key = localDateKey(s.dt, tzSec);
        if (!groups[key]) {
            groups[key] = [];
            order.push(key);
        }
        groups[key].push(s);
    }

    var out = [];
    for (var k = 0; k < order.length && out.length < 6; k++) {
        var dk = order[k];
        var arr = groups[dk];
        var hi = -999;
        var lo = 999;
        var pop = 0;
        var rain = 0;
        var windMax = 0;
        var humSum = 0;
        var bestMid = arr[0];
        var bestDist = 9999;

        for (var j = 0; j < arr.length; j++) {
            var st = arr[j];
            var stMax = st.tmax !== undefined ? st.tmax : st.temp;
            var stMin = st.tmin !== undefined ? st.tmin : st.temp;
            if (stMax > hi) hi = stMax;
            if (stMin < lo) lo = stMin;
            if ((st.pop || 0) > pop) pop = st.pop || 0;
            rain += Number(st.rain3h || 0);
            if ((st.windMs || 0) > windMax) windMax = st.windMs || 0;
            humSum += Number(st.hum || 0);

            var lp = localParts(st.dt, tzSec);
            var dist = Math.abs((lp.hh * 60 + lp.mm) - 720);
            if (dist < bestDist) {
                bestDist = dist;
                bestMid = st;
            }
        }

        out.push({
            key: dk,
            dt: arr[0].dt,
            hi: hi,
            lo: lo,
            pop: Math.round(pop),
            rain: Math.round(rain * 10) / 10,
            windMax: windMax,
            hum: Math.round(humSum / arr.length),
            id: bestMid.id,
            icon: bestMid.icon,
            desc: bestMid.desc
        });
    }
    return out;
}

// ── OpenWeather normalizers (for compatibility & tests) ─────────────────────

function normalizeCurrent(json) {
    if (!json || typeof json !== "object") return null;
    var main = json.main || {};
    var wind = json.wind || {};
    var clouds = json.clouds || {};
    var sys = json.sys || {};
    var w0 = (json.weather && json.weather.length > 0) ? json.weather[0] : {};
    var rain = json.rain || {};
    var snow = json.snow || {};
    var rawIcon = String(w0.icon || "");
    var night = rawIcon.length > 0
        ? rawIcon.charAt(rawIcon.length - 1) === "n"
        : isNight(json.dt, sys.sunrise, sys.sunset);
    var id = Number(w0.id || 800);
    return {
        dt: Number(json.dt || 0),
        tz: Number(json.timezone || 0),
        temp: Number(main.temp !== undefined ? main.temp : 0),
        feels: Number(main.feels_like !== undefined ? main.feels_like : (main.temp || 0)),
        hum: Number(main.humidity !== undefined ? main.humidity : 0),
        pres: Number(main.pressure !== undefined ? main.pressure : 1013),
        grnd: main.grnd_level !== undefined ? Number(main.grnd_level) : null,
        vis: (json.visibility !== undefined && json.visibility !== null) ? Number(json.visibility) : null,
        windMs: Number(wind.speed !== undefined ? wind.speed : 0),
        gustMs: (wind.gust !== undefined && wind.gust !== null) ? Number(wind.gust) : Number(wind.speed || 0),
        deg: Number(wind.deg !== undefined ? wind.deg : 0),
        clouds: Number(clouds.all !== undefined ? clouds.all : 0),
        rain1h: Number(rain["1h"] !== undefined ? rain["1h"] : 0),
        snow1h: Number(snow["1h"] !== undefined ? snow["1h"] : 0),
        id: id,
        isNight: night,
        icon: iconFor(id, night),
        desc: capitalize(w0.description || "")
    };
}

function normalizeForecast(json) {
    if (!json || typeof json !== "object") return { tz: 0, steps: [] };
    var tz = Number((json.city && json.city.timezone) || 0);
    var list = json.list || [];
    var steps = [];
    for (var i = 0; i < list.length && steps.length < 40; i++) {
        var item = list[i] || {};
        var main = item.main || {};
        var wind = item.wind || {};
        var w0 = (item.weather && item.weather.length > 0) ? item.weather[0] : {};
        var rain = item.rain || {};
        var snow = item.snow || {};
        var rawIcon = String(w0.icon || "");
        var night = rawIcon.length > 0 && rawIcon.charAt(rawIcon.length - 1) === "n";
        var id = Number(w0.id || 800);
        var t = Number(main.temp !== undefined ? main.temp : 0);
        steps.push({
            dt: Number(item.dt || 0),
            temp: t,
            tmin: Number(main.temp_min !== undefined ? main.temp_min : t),
            tmax: Number(main.temp_max !== undefined ? main.temp_max : t),
            id: id,
            isNight: night,
            icon: iconFor(id, night),
            desc: capitalize(w0.description || ""),
            pop: Math.round(clamp(Number(item.pop || 0), 0, 1) * 100),
            rain3h: Number(rain["3h"] !== undefined ? rain["3h"] : (snow["3h"] !== undefined ? snow["3h"] : 0)),
            windMs: Number(wind.speed !== undefined ? wind.speed : 0),
            hum: Number(main.humidity !== undefined ? main.humidity : 0)
        });
    }
    return { tz: tz, steps: steps };
}

function normalizeAir(json) {
    if (!json || !json.list || json.list.length === 0) return null;
    var item = json.list[0] || {};
    var c = item.components || {};
    return {
        dt: Number(item.dt || 0),
        aqi: clamp(Number((item.main && item.main.aqi) || 1), 1, 5),
        comps: {
            co: c.co !== undefined ? Number(c.co) : null,
            no: c.no !== undefined ? Number(c.no) : null,
            no2: c.no2 !== undefined ? Number(c.no2) : null,
            o3: c.o3 !== undefined ? Number(c.o3) : null,
            so2: c.so2 !== undefined ? Number(c.so2) : null,
            pm2_5: c.pm2_5 !== undefined ? Number(c.pm2_5) : null,
            pm10: c.pm10 !== undefined ? Number(c.pm10) : null,
            nh3: c.nh3 !== undefined ? Number(c.nh3) : null
        }
    };
}

function normalizeAirForecast(json) {
    if (!json || !json.list) return { hours: [] };
    var hours = [];
    for (var i = 0; i < json.list.length && hours.length < 96; i++) {
        var it = json.list[i] || {};
        hours.push({
            dt: Number(it.dt || 0),
            aqi: clamp(Number((it.main && it.main.aqi) || 1), 1, 5)
        });
    }
    return { hours: hours };
}

// ── Open-Meteo normalizers (keyless primary backend) ────────────────────────

function normalizeOpenMeteoWeather(json, lang) {
    if (!json || typeof json !== "object") return null;
    var tz = Number(json.utc_offset_seconds || 0);
    var cur = json.current || {};
    var daily = json.daily || {};
    var hourly = json.hourly || {};

    var sunrise = (daily.sunrise && daily.sunrise.length > 0) ? Number(daily.sunrise[0]) : 0;
    var sunset = (daily.sunset && daily.sunset.length > 0) ? Number(daily.sunset[0]) : 0;
    var curDt = Number(cur.time || Math.floor(Date.now() / 1000));
    var curWmo = Number(cur.weather_code !== undefined ? cur.weather_code : 0);
    var curId = wmoToOwmId(curWmo);
    var curNight = (cur.is_day !== undefined) ? (Number(cur.is_day) === 0) : isNight(curDt, sunrise, sunset);

    // Visibility may come from current.visibility or nearest hourly.visibility
    var vis = (cur.visibility !== undefined && cur.visibility !== null) ? Number(cur.visibility) : null;
    if (vis === null && hourly.time && hourly.visibility) {
        for (var vi = 0; vi < hourly.time.length; vi++) {
            if (hourly.time[vi] >= curDt - 1800) {
                if (hourly.visibility[vi] !== null && hourly.visibility[vi] !== undefined) {
                    vis = Number(hourly.visibility[vi]);
                }
                break;
            }
        }
    }
    if (vis !== null && vis > 10000) vis = 10000;

    var windMs = Number(cur.wind_speed_10m !== undefined ? cur.wind_speed_10m : 0);
    var gustMs = (cur.wind_gusts_10m !== undefined && cur.wind_gusts_10m !== null)
        ? Number(cur.wind_gusts_10m) : windMs;
    var rain1h = Number(cur.rain !== undefined ? cur.rain : (cur.precipitation !== undefined ? cur.precipitation : 0));
    var snow1h = Number(cur.snowfall !== undefined ? cur.snowfall : 0);

    var current = {
        dt: curDt,
        temp: Number(cur.temperature_2m !== undefined ? cur.temperature_2m : 0),
        feels: Number(cur.apparent_temperature !== undefined ? cur.apparent_temperature : (cur.temperature_2m || 0)),
        hum: Number(cur.relative_humidity_2m !== undefined ? cur.relative_humidity_2m : 0),
        pres: Number(cur.pressure_msl !== undefined ? cur.pressure_msl : 1013),
        grnd: (cur.surface_pressure !== undefined && cur.surface_pressure !== null) ? Number(cur.surface_pressure) : null,
        vis: vis,
        windMs: windMs,
        gustMs: gustMs,
        deg: Number(cur.wind_direction_10m !== undefined ? cur.wind_direction_10m : 0),
        clouds: Number(cur.cloud_cover !== undefined ? cur.cloud_cover : 0),
        rain1h: rain1h,
        snow1h: snow1h,
        id: curId,
        isNight: curNight,
        icon: iconFor(curId, curNight),
        desc: wmoDescription(curWmo, lang),
        sunrise: sunrise,
        sunset: sunset
    };

    // Build 40 3-hour steps starting from current hour
    var steps = [];
    var hTimes = hourly.time || [];
    var startIdx = 0;
    for (var hi = 0; hi < hTimes.length; hi++) {
        if (Number(hTimes[hi]) >= curDt - 1800) {
            startIdx = hi;
            break;
        }
    }
    for (var idx = startIdx; idx < hTimes.length && steps.length < 40; idx += 3) {
        var dt = Number(hTimes[idx]);
        var t0 = Number((hourly.temperature_2m && hourly.temperature_2m[idx]) || 0);
        var tMin = t0;
        var tMax = t0;
        var popMax = 0;
        var rainSum = 0;
        var wMax = 0;
        for (var sub = 0; sub < 3 && (idx + sub) < hTimes.length; sub++) {
            var si = idx + sub;
            var tv = Number((hourly.temperature_2m && hourly.temperature_2m[si]) || t0);
            if (tv < tMin) tMin = tv;
            if (tv > tMax) tMax = tv;
            var pv = Number((hourly.precipitation_probability && hourly.precipitation_probability[si]) || 0);
            if (pv > popMax) popMax = pv;
            var rv = Number((hourly.precipitation && hourly.precipitation[si]) || 0);
            rainSum += rv;
            var wv = Number((hourly.wind_speed_10m && hourly.wind_speed_10m[si]) || 0);
            if (wv > wMax) wMax = wv;
        }
        var swmo = Number((hourly.weather_code && hourly.weather_code[idx]) || 0);
        var sid = wmoToOwmId(swmo);
        var snight = (hourly.is_day && hourly.is_day[idx] !== undefined)
            ? (Number(hourly.is_day[idx]) === 0)
            : false;
        steps.push({
            dt: dt,
            temp: t0,
            tmin: tMin,
            tmax: tMax,
            id: sid,
            isNight: snight,
            icon: iconFor(sid, snight),
            desc: wmoDescription(swmo, lang),
            pop: clamp(Math.round(popMax), 0, 100),
            rain3h: Math.round(rainSum * 10) / 10,
            windMs: wMax,
            hum: Math.round(Number((hourly.relative_humidity_2m && hourly.relative_humidity_2m[idx]) || 0))
        });
    }

    var days = aggregateDays(steps, tz);
    // Refine day hi/lo with Open-Meteo daily if matching date key
    if (daily.time && daily.temperature_2m_max && daily.temperature_2m_min) {
        var dMap = {};
        for (var di = 0; di < daily.time.length; di++) {
            var dk = localDateKey(Number(daily.time[di]), tz);
            dMap[dk] = {
                hi: Number(daily.temperature_2m_max[di]),
                lo: Number(daily.temperature_2m_min[di])
            };
        }
        for (var dj = 0; dj < days.length; dj++) {
            var dm = dMap[days[dj].key];
            if (dm) {
                days[dj].hi = dm.hi;
                days[dj].lo = dm.lo;
            }
        }
    }

    return {
        tz: tz,
        current: current,
        steps: steps,
        days: days
    };
}

function normalizeOpenMeteoAir(json) {
    if (!json || typeof json !== "object") return { air: null, airHours: [] };
    var cur = json.current || {};
    var hourly = json.hourly || {};

    var comps = {
        co: (cur.carbon_monoxide !== undefined && cur.carbon_monoxide !== null) ? Number(cur.carbon_monoxide) : null,
        no: null, // Open-Meteo does not provide NO separately
        no2: (cur.nitrogen_dioxide !== undefined && cur.nitrogen_dioxide !== null) ? Number(cur.nitrogen_dioxide) : null,
        o3: (cur.ozone !== undefined && cur.ozone !== null) ? Number(cur.ozone) : null,
        so2: (cur.sulphur_dioxide !== undefined && cur.sulphur_dioxide !== null) ? Number(cur.sulphur_dioxide) : null,
        pm2_5: (cur.pm2_5 !== undefined && cur.pm2_5 !== null) ? Number(cur.pm2_5) : null,
        pm10: (cur.pm10 !== undefined && cur.pm10 !== null) ? Number(cur.pm10) : null,
        nh3: (cur.ammonia !== undefined && cur.ammonia !== null) ? Number(cur.ammonia) : null
    };

    // Derive OWM 1..5 index from worst indexed pollutant (fallback to european_aqi mapping)
    var maxIdx = 0;
    for (var i = 0; i < POLLUTANT_META.length; i++) {
        var meta = POLLUTANT_META[i];
        if (!meta.indexed) continue;
        var idx = pollutantIndex(meta.code, comps[meta.code]);
        if (idx > maxIdx) maxIdx = idx;
    }
    var aqi = maxIdx > 0 ? maxIdx : eaqiToOwmAqi(cur.european_aqi);

    var curDt = Number(cur.time || Math.floor(Date.now() / 1000));
    var air = {
        dt: curDt,
        aqi: clamp(aqi, 1, 5),
        comps: comps
    };

    var airHours = [];
    var hTimes = hourly.time || [];
    var startIdx = 0;
    for (var hi = 0; hi < hTimes.length; hi++) {
        if (Number(hTimes[hi]) >= curDt - 1800) {
            startIdx = hi;
            break;
        }
    }
    for (var k = startIdx; k < hTimes.length && airHours.length < 96; k++) {
        var hAqi = 0;
        var codes = [
            ["pm2_5", hourly.pm2_5],
            ["pm10", hourly.pm10],
            ["o3", hourly.ozone],
            ["no2", hourly.nitrogen_dioxide],
            ["so2", hourly.sulphur_dioxide],
            ["co", hourly.carbon_monoxide]
        ];
        for (var ci = 0; ci < codes.length; ci++) {
            var arr = codes[ci][1];
            if (arr && arr[k] !== null && arr[k] !== undefined) {
                var pIdx = pollutantIndex(codes[ci][0], arr[k]);
                if (pIdx > hAqi) hAqi = pIdx;
            }
        }
        if (hAqi === 0 && hourly.european_aqi && hourly.european_aqi[k] !== null && hourly.european_aqi[k] !== undefined) {
            hAqi = eaqiToOwmAqi(hourly.european_aqi[k]);
        }
        airHours.push({
            dt: Number(hTimes[k]),
            aqi: clamp(hAqi || 1, 1, 5)
        });
    }

    return { air: air, airHours: airHours };
}

// ── Slippy map tile projection (Web Mercator) ───────────────────────────────

function tileXY(lat, lon, zoom) {
    var z = clamp(Math.round(Number(zoom || 6)), 0, 19);
    var n = Math.pow(2, z);
    var clampedLat = clamp(Number(lat || 0), -85.05112878, 85.05112878);
    var latRad = clampedLat * Math.PI / 180.0;
    var xFloat = (Number(lon || 0) + 180.0) / 360.0 * n;
    var yFloat = (1.0 - Math.log(Math.tan(latRad) + 1.0 / Math.cos(latRad)) / Math.PI) / 2.0 * n;
    return {
        x: Math.floor(xFloat),
        y: Math.floor(yFloat),
        xFloat: xFloat,
        yFloat: yFloat,
        n: n
    };
}

function wrapTileX(x, z) {
    var n = Math.pow(2, clamp(Math.round(Number(z || 6)), 0, 19));
    return ((x % n) + n) % n;
}
