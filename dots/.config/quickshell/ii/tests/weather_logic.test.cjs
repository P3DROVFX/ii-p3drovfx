const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const test = require('node:test');
const vm = require('node:vm');

const source = fs.readFileSync(path.join(__dirname, '../apps/weather/logic/WeatherLogic.js'), 'utf8');
const WL = vm.runInThisContext(`(() => {
    ${source.replace(/^\.pragma library/, '')}
    return {
        POLLUTANT_META,
        normalizeCurrent,
        normalizeForecast,
        normalizeAir,
        normalizeAirForecast,
        normalizeOpenMeteoWeather,
        normalizeOpenMeteoAir,
        aggregateDays,
        dewPoint,
        beaufort,
        compassLabel,
        windArrowRotation,
        pollutantIndex,
        aqiLabel,
        dominantPollutants,
        iconFor,
        wmoToOwmId,
        wmoDescription,
        owmLangFor,
        isNight,
        localParts,
        localDateKey,
        fmtHour,
        fmtShortDate,
        weekdayShort,
        fmtDuration,
        convertTemp,
        convertWind,
        convertPressure,
        fmtTemp,
        fmtWind,
        fmtPressure,
        fmtVisibility,
        daylight,
        untilSunset,
        sunProgress,
        humidityWord,
        pressureWord,
        visibilityLevel,
        visibilityWord,
        feelsNote,
        tileXY,
        wrapTileX
    };
})()`);

test('daily aggregation handles negative and positive timezones across midnight', () => {
    // 2026-12-14 01:00 UTC
    // In UTC-3 (-10800): 2026-12-13 22:00
    // In UTC+9 (+32400): 2026-12-14 10:00
    const baseUtc = Date.UTC(2026, 11, 14, 1, 0, 0) / 1000;
    const steps = [
        { dt: baseUtc,          temp: 24, tmin: 23, tmax: 25, id: 800, icon: 'clear_night', desc: 'Clear', pop: 10, rain3h: 0, windMs: 3, hum: 70 },
        { dt: baseUtc + 10800,  temp: 22, tmin: 21, tmax: 23, id: 801, icon: 'partly_cloudy_night', desc: 'Clouds', pop: 20, rain3h: 0.5, windMs: 4, hum: 80 },
        { dt: baseUtc + 43200,  temp: 30, tmin: 28, tmax: 31, id: 500, icon: 'rainy', desc: 'Light rain', pop: 60, rain3h: 2.1, windMs: 6, hum: 60 },
    ];

    const daysNeg = WL.aggregateDays(steps, -10800);
    assert.equal(daysNeg.length, 2);
    assert.equal(daysNeg[0].key, '2026-12-13');
    assert.equal(daysNeg[1].key, '2026-12-14');
    assert.equal(daysNeg[1].hi, 31);
    assert.equal(daysNeg[1].lo, 21);
    assert.equal(daysNeg[1].pop, 60);
    assert.equal(daysNeg[1].rain, 2.6);
    assert.equal(daysNeg[1].icon, 'rainy');

    const daysPos = WL.aggregateDays(steps, 32400);
    assert.equal(daysPos.length, 1);
    assert.equal(daysPos[0].key, '2026-12-14');
    assert.equal(daysPos[0].hi, 31);
    assert.equal(daysPos[0].lo, 21);
});

test('AQI pollutant thresholds at exact boundaries and just above', () => {
    assert.equal(WL.pollutantIndex('pm2_5', 9.9), 1);
    assert.equal(WL.pollutantIndex('pm2_5', 10), 2);
    assert.equal(WL.pollutantIndex('pm2_5', 25), 3);
    assert.equal(WL.pollutantIndex('pm2_5', 50), 4);
    assert.equal(WL.pollutantIndex('pm2_5', 75), 5);

    assert.equal(WL.pollutantIndex('so2', 19.9), 1);
    assert.equal(WL.pollutantIndex('so2', 20), 2);
    assert.equal(WL.pollutantIndex('so2', 350), 5);

    assert.equal(WL.pollutantIndex('co', 4399), 1);
    assert.equal(WL.pollutantIndex('co', 4400), 2);
    assert.equal(WL.pollutantIndex('co', 15400), 5);

    // Non-indexed pollutants always return 0
    assert.equal(WL.pollutantIndex('no', 500), 0);
    assert.equal(WL.pollutantIndex('nh3', 500), 0);
    assert.equal(WL.pollutantIndex('pm2_5', null), 0);

    const dom = WL.dominantPollutants({ pm2_5: 15, o3: 70, pm10: 5, no2: 10, so2: 5, co: 200, no: 50, nh3: 10 });
    assert.deepEqual(dom, ['PM2.5', 'O₃']);
});

test('Beaufort scale boundaries in m/s', () => {
    assert.deepEqual(WL.beaufort(0), { force: 0, label: 'Calm' });
    assert.deepEqual(WL.beaufort(0.9 / 3.6), { force: 0, label: 'Calm' });
    assert.deepEqual(WL.beaufort(1.0 / 3.6), { force: 1, label: 'Light air' });
    assert.deepEqual(WL.beaufort(6.0 / 3.6), { force: 2, label: 'Light breeze' });
    assert.deepEqual(WL.beaufort(12.0 / 3.6), { force: 3, label: 'Gentle breeze' });
    assert.deepEqual(WL.beaufort(20.0 / 3.6), { force: 4, label: 'Moderate breeze' });
    assert.deepEqual(WL.beaufort(29.0 / 3.6), { force: 5, label: 'Fresh breeze' });
    assert.deepEqual(WL.beaufort(39.0 / 3.6), { force: 6, label: 'Strong breeze' });
    assert.deepEqual(WL.beaufort(50.0 / 3.6), { force: 7, label: 'Near gale' });
    assert.deepEqual(WL.beaufort(62.0 / 3.6), { force: 8, label: 'Gale' });
});

test('unit conversions for temperature, wind, and pressure', () => {
    assert.equal(Math.round(WL.convertTemp(0, 'F')), 32);
    assert.equal(Math.round(WL.convertTemp(100, 'F')), 212);
    assert.equal(WL.fmtTemp(27.4, 'C'), '27°');
    assert.equal(WL.fmtTemp(27.4, 'C', true), '27°C');

    assert.equal(WL.fmtWind(10, 'kmh'), '36 km/h');
    assert.equal(WL.fmtWind(10, 'ms'), '10.0 m/s');
    assert.equal(WL.fmtWind(10, 'mph'), '22 mph');

    assert.equal(WL.fmtPressure(1013, 'hpa'), '1013 hPa');
    assert.equal(WL.fmtPressure(1013, 'mmhg'), '760 mmHg');
    assert.equal(WL.fmtPressure(1013, 'inhg'), '29.91 inHg');
});

test('day and night icon mapping', () => {
    assert.equal(WL.iconFor(800, false), 'clear_day');
    assert.equal(WL.iconFor(800, true), 'clear_night');
    assert.equal(WL.iconFor(801, false), 'partly_cloudy_day');
    assert.equal(WL.iconFor(802, true), 'partly_cloudy_night');
    assert.equal(WL.iconFor(804, false), 'cloud');
    assert.equal(WL.iconFor(211, false), 'thunderstorm');
    assert.equal(WL.iconFor(501, true), 'rainy');
    assert.equal(WL.iconFor(511, false), 'weather_mix');
    assert.equal(WL.iconFor(601, false), 'weather_snowy');
    assert.equal(WL.iconFor(741, false), 'foggy');
    assert.equal(WL.iconFor(781, false), 'tornado');
});

test('tileXY Web Mercator projection', () => {
    // Equator / Prime Meridian at zoom 2 -> tile (2, 2)
    const origin = WL.tileXY(0, 0, 2);
    assert.equal(origin.x, 2);
    assert.equal(origin.y, 2);

    // Recife (-8.0539, -34.8811) at zoom 6
    const recife = WL.tileXY(-8.0539, -34.8811, 6);
    assert.equal(recife.x, 25);
    assert.equal(recife.y, 33);
    assert.equal(WL.wrapTileX(-1, 6), 63);
    assert.equal(WL.wrapTileX(64, 6), 0);
});

test('normalization with missing optional fields (rain, gust, visibility)', () => {
    const cur = WL.normalizeCurrent({
        dt: 1700000000,
        timezone: -10800,
        main: { temp: 26, feels_like: 28, humidity: 70, pressure: 1012 },
        wind: { speed: 4.5, deg: 135 },
        clouds: { all: 40 },
        weather: [{ id: 801, description: 'few clouds', icon: '02d' }],
        sys: { sunrise: 1699950000, sunset: 1699995000 }
    });
    assert.equal(cur.rain1h, 0);
    assert.equal(cur.snow1h, 0);
    assert.equal(cur.gustMs, 4.5);
    assert.equal(cur.vis, null);
    assert.equal(cur.desc, 'Few clouds');
    assert.equal(cur.icon, 'partly_cloudy_day');
    assert.equal(WL.compassLabel(cur.deg), 'SE');
    assert.equal(WL.windArrowRotation(cur.deg), 315);

    // Open-Meteo normalization with missing optional visibility/gusts
    const om = WL.normalizeOpenMeteoWeather({
        utc_offset_seconds: -10800,
        current: {
            time: 1700000000,
            temperature_2m: 27,
            apparent_temperature: 29,
            relative_humidity_2m: 72,
            pressure_msl: 1014,
            wind_speed_10m: 5,
            wind_direction_10m: 90,
            cloud_cover: 50,
            weather_code: 2,
            is_day: 1
        },
        hourly: {
            time: [1700000000, 1700003600, 1700007200, 1700010800],
            temperature_2m: [27, 28, 27, 26],
            relative_humidity_2m: [72, 70, 74, 76],
            precipitation_probability: [10, 20, 30, 15],
            precipitation: [0, 0.2, 0.3, 0],
            weather_code: [2, 2, 61, 2],
            wind_speed_10m: [5, 6, 5.5, 4],
            is_day: [1, 1, 1, 0]
        },
        daily: {
            time: [1699930800],
            sunrise: [1699950000],
            sunset: [1699995000],
            temperature_2m_max: [30],
            temperature_2m_min: [23]
        }
    }, 'en');
    assert.equal(om.current.vis, null);
    assert.equal(om.current.gustMs, 5);
    assert.equal(om.current.icon, 'partly_cloudy_day');
    assert.equal(om.steps.length, 2);
    assert.equal(om.steps[0].pop, 30);
    assert.equal(om.steps[0].rain3h, 0.5);
    assert.equal(om.days[0].hi, 30);
    assert.equal(om.days[0].lo, 23);
});

test('Magnus dew point and sun progress helpers', () => {
    const dp = WL.dewPoint(28, 70);
    assert.ok(dp > 21 && dp < 23);
    assert.equal(WL.daylight(1000, 1000 + 12 * 3600), 720);
    assert.equal(WL.sunProgress(1000 + 6 * 3600, 1000, 1000 + 12 * 3600), 0.5);
    assert.equal(WL.sunProgress(500, 1000, 1000 + 12 * 3600), 0);
    assert.equal(WL.fmtDuration(272), '4 h 32');
});
