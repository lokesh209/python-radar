const express = require('express');
const cors = require('cors');
const { exec } = require('child_process');
const path = require('path');
const fs = require('fs');
const glob = require('fast-glob');
const jwt = require('jsonwebtoken');
const bcrypt = require('bcryptjs');
const db = require('./db');

const JWT_SECRET = 'python_radar_secret_2026_super_secure';

const app = express();
app.use(cors());
app.use(express.json());

// Authentication Middleware
const authenticateToken = (req, res, next) => {
    const authHeader = req.headers['authorization'];
    const token = authHeader && authHeader.split(' ')[1];
    if (!token) return res.status(401).json({ error: 'Access token required' });

    jwt.verify(token, JWT_SECRET, (err, user) => {
        if (err) return res.status(403).json({ error: 'Invalid or expired token' });
        req.user = user;
        next();
    });
};

// ═══════════════════════════════════════════════════
// AUTHENTICATION ENDPOINTS
// ═══════════════════════════════════════════════════

// Signup
app.post('/auth/signup', async (req, res) => {
    try {
        const { name, email, password } = req.body;
        if (!name || !email || !password) return res.status(400).json({ error: 'Missing required fields' });

        // Hash password
        const salt = await bcrypt.genSalt(10);
        const passwordHash = await bcrypt.hash(password, salt);

        // Insert into DB
        const stmt = db.prepare('INSERT INTO users (name, email, password_hash) VALUES (?, ?, ?)');
        const info = stmt.run(name, email, passwordHash);

        // Generate JWT
        const user = { id: info.lastInsertRowid, name, email };
        const token = jwt.sign(user, JWT_SECRET, { expiresIn: '30d' });

        res.json({ success: true, token, user });
    } catch (err) {
        if (err.message.includes('UNIQUE constraint failed')) {
            return res.status(400).json({ error: 'Email already exists' });
        }
        res.status(500).json({ error: err.message });
    }
});

// Login
app.post('/auth/login', async (req, res) => {
    try {
        const { email, password } = req.body;
        if (!email || !password) return res.status(400).json({ error: 'Missing email or password' });

        const userRow = db.prepare('SELECT * FROM users WHERE email = ?').get(email);
        if (!userRow) return res.status(401).json({ error: 'Invalid credentials' });

        const validPassword = await bcrypt.compare(password, userRow.password_hash);
        if (!validPassword) return res.status(401).json({ error: 'Invalid credentials' });

        const user = { id: userRow.id, name: userRow.name, email: userRow.email };
        const token = jwt.sign(user, JWT_SECRET, { expiresIn: '30d' });

        res.json({ success: true, token, user });
    } catch (err) {
        res.status(500).json({ error: err.message });
    }
});

// Get Me
app.get('/auth/me', authenticateToken, (req, res) => {
    const userRow = db.prepare('SELECT id, name, email, created_at FROM users WHERE id = ?').get(req.user.id);
    if (!userRow) return res.status(404).json({ error: 'User not found' });
    res.json(userRow);
});

const ROOT_DIR = path.resolve(__dirname, '..');
const FORECASTS_DIR = path.join(ROOT_DIR, 'outputs', 'daily_forecasts');
const ARCHIVES_DIR = path.join(ROOT_DIR, 'outputs', 'archives');
const DOWNLOADS_DIR = path.join(ROOT_DIR, 'outputs', 'downloads');

// Ensure directories exist
[FORECASTS_DIR, ARCHIVES_DIR, DOWNLOADS_DIR].forEach(d => {
    if (!fs.existsSync(d)) fs.mkdirSync(d, { recursive: true });
});

// Helper to get exactly today's YYYY-MM-DD in eastern time
function getTodayString() {
    return new Date().toLocaleDateString('en-CA', { timeZone: 'America/New_York' });
}

// Helper to get current time as HHmmss in eastern time
function getTimeString() {
    const now = new Date();
    const parts = now.toLocaleTimeString('en-US', { timeZone: 'America/New_York', hour12: false, hour: '2-digit', minute: '2-digit', second: '2-digit' });
    return parts.replace(/:/g, '');
}

// Helper to read forecast data from a given directory + dateStr
function readForecastData(dir, dateStr) {
    const geojsonFile = path.join(dir, `Forecast_${dateStr}.geojson`);
    let geojson = null;
    if (fs.existsSync(geojsonFile)) {
        geojson = JSON.parse(fs.readFileSync(geojsonFile, 'utf8'));
    }

    const histJsonFile = path.join(dir, `Forecast_${dateStr}_historical.geojson`);
    let histGeojson = null;
    if (fs.existsSync(histJsonFile)) {
        histGeojson = JSON.parse(fs.readFileSync(histJsonFile, 'utf8'));
    }

    const pngFile = path.join(dir, `Forecast_${dateStr}.png`);
    let generatedAt = null;
    if (fs.existsSync(pngFile)) {
        generatedAt = fs.statSync(pngFile).mtime.toISOString();
    }

    const hasHist = fs.existsSync(path.join(dir, `Forecast_${dateStr}_historical_overlay.png`));

    return { geojson, histGeojson, generatedAt, hasHist };
}

// Serve static maps from all three directories
app.use('/maps/archives', express.static(ARCHIVES_DIR));
app.use('/maps/downloads', express.static(DOWNLOADS_DIR));
app.use('/maps', express.static(FORECASTS_DIR));

// ═══════════════════════════════════════════════════
// 1. GET /latest — Serve the official archive for today, fallback to daily_forecasts
// ═══════════════════════════════════════════════════
app.get('/latest', async (req, res) => {
    try {
        // Try archives first (official 6 PM forecasts)
        let dir = ARCHIVES_DIR;
        let files = await glob('Forecast_*.png', { cwd: ARCHIVES_DIR, absolute: false });
        let baseFiles = files.filter(f => !f.includes('_historical')).sort();

        // Fallback to daily_forecasts
        if (baseFiles.length === 0) {
            dir = FORECASTS_DIR;
            files = await glob('Forecast_*.png', { cwd: FORECASTS_DIR, absolute: false });
            baseFiles = files.filter(f => !f.includes('_historical')).sort();
        }

        if (baseFiles.length === 0) {
            return res.status(404).json({ error: "No prediction maps exist yet." });
        }

        const latestFile = baseFiles[baseFiles.length - 1];
        const dateStr = latestFile.match(/Forecast_(.*?)\.png/)[1];
        const data = readForecastData(dir, dateStr);
        const mapPrefix = dir === ARCHIVES_DIR ? '/maps/archives' : '/maps';

        console.log(`[GET /latest] Serving from ${dir === ARCHIVES_DIR ? 'archives' : 'daily_forecasts'}: ${dateStr}`);

        res.json({
            date: dateStr,
            source: dir === ARCHIVES_DIR ? 'archive' : 'live',
            generatedAt: data.generatedAt,
            geojson: data.geojson,
            historicalGeojson: data.histGeojson,
            predictionUrl: `${mapPrefix}/Forecast_${dateStr}.png`,
            historicalUrl: data.hasHist ? `${mapPrefix}/Forecast_${dateStr}_historical_overlay.png` : null
        });
    } catch (err) {
        console.error(err);
        res.status(500).json({ error: err.message });
    }
});

// ═══════════════════════════════════════════════════
// 2. GET /archives — Official daily 6 PM forecasts (one per day)
// ═══════════════════════════════════════════════════
app.get('/archives', async (req, res) => {
    try {
        const files = await glob('Forecast_*.png', { cwd: ARCHIVES_DIR, absolute: false });
        const baseFiles = files.filter(f => !f.includes('_historical')).sort((a, b) => b.localeCompare(a));

        const archives = baseFiles.map(f => {
            const dateStr = f.match(/Forecast_(.*?)\.png/)[1];
            let timeStr = '6:00 PM';
            try {
                const stats = fs.statSync(path.join(ARCHIVES_DIR, f));
                timeStr = stats.mtime.toLocaleTimeString('en-US', { hour: 'numeric', minute: '2-digit', hour12: true });
            } catch (e) { }

            return {
                id: dateStr,
                title: `Daily Forecast — ${dateStr}`,
                subtitle: `Generated at ${timeStr}`,
                date: dateStr,
                source: 'archive'
            };
        });

        res.json(archives);
    } catch (err) {
        res.status(500).json({ error: err.message });
    }
});

// ═══════════════════════════════════════════════════
// 3. GET /archive/:date — Serve specific archived forecast
// ═══════════════════════════════════════════════════
app.get('/archive/:date', (req, res) => {
    try {
        const dateStr = req.params.date;
        const data = readForecastData(ARCHIVES_DIR, dateStr);

        res.json({
            date: dateStr,
            source: 'archive',
            generatedAt: data.generatedAt,
            geojson: data.geojson,
            historicalGeojson: data.histGeojson,
            predictionUrl: `/maps/archives/Forecast_${dateStr}.png`,
            historicalUrl: data.hasHist ? `/maps/archives/Forecast_${dateStr}_historical_overlay.png` : null
        });
    } catch (err) {
        res.status(500).json({ error: err.message });
    }
});

// ═══════════════════════════════════════════════════
// 4. GET /downloads — User-specific timestamped downloads
// ═══════════════════════════════════════════════════
app.get('/downloads', authenticateToken, (req, res) => {
    try {
        // Fetch user's downloads from DB
        const userDownloads = db.prepare('SELECT * FROM downloads WHERE user_id = ? ORDER BY created_at DESC').all(req.user.id);

        const downloads = userDownloads.map(row => {
            const f = `Forecast_${row.download_id}.png`;
            const dateStr = row.forecast_date;
            const timeCode = row.download_id.split('_')[1] || '';
            const id = row.download_id;

            let timeStr = '';
            if (timeCode) {
                const h = parseInt(timeCode.substring(0, 2));
                const m = timeCode.substring(2, 4);
                const ampm = h >= 12 ? 'PM' : 'AM';
                const h12 = h > 12 ? h - 12 : h === 0 ? 12 : h;
                timeStr = `${h12}:${m} ${ampm}`;
            }

            let generatedAt = row.created_at; // use from DB or file

            return {
                id: id,
                title: `Custom Prediction — ${dateStr}`,
                subtitle: timeStr ? `Downloaded at ${timeStr}` : 'Downloaded',
                date: dateStr,
                timeCode: timeCode,
                generatedAt: generatedAt,
                source: 'download'
            };
        });

        res.json(downloads);
    } catch (err) {
        res.status(500).json({ error: err.message });
    }
});

// ═══════════════════════════════════════════════════
// 5. GET /download/:id — Serve a specific user download
// ═══════════════════════════════════════════════════
app.get('/download/:id', authenticateToken, (req, res) => {
    try {
        const id = req.params.id; // e.g. "2026-03-13_204900"

        // Verify ownership
        const row = db.prepare('SELECT id FROM downloads WHERE download_id = ? AND user_id = ?').get(id, req.user.id);
        if (!row) {
            return res.status(403).json({ error: 'You do not have access to this download' });
        }

        const data = readForecastData(DOWNLOADS_DIR, id);

        res.json({
            date: id.split('_')[0] + '-' + id.split('_')[1] + '-' + id.split('_')[2],
            id: id,
            source: 'download',
            generatedAt: data.generatedAt,
            geojson: data.geojson,
            historicalGeojson: data.histGeojson,
            predictionUrl: `/maps/downloads/Forecast_${id}.png`,
            historicalUrl: data.hasHist ? `/maps/downloads/Forecast_${id}_historical_overlay.png` : null
        });
    } catch (err) {
        res.status(500).json({ error: err.message });
    }
});

// ═══════════════════════════════════════════════════
// 6. POST /download-current — Save current prediction as a timestamped download
// ═══════════════════════════════════════════════════
app.post('/download-current', authenticateToken, (req, res) => {
    try {
        const dateStr = getTodayString();
        const timeStr = getTimeString();
        const downloadId = `${dateStr}_${timeStr}`;

        // Copy all related files from daily_forecasts to downloads with timestamp
        const extensions = ['.png', '.tif', '.geojson'];
        const extras = ['_historical_overlay.png', '_historical.geojson'];
        let copiedCount = 0;

        extensions.forEach(ext => {
            const src = path.join(FORECASTS_DIR, `Forecast_${dateStr}${ext}`);
            const dst = path.join(DOWNLOADS_DIR, `Forecast_${downloadId}${ext}`);
            if (fs.existsSync(src)) { fs.copyFileSync(src, dst); copiedCount++; }
        });

        extras.forEach(suffix => {
            const src = path.join(FORECASTS_DIR, `Forecast_${dateStr}${suffix}`);
            const dst = path.join(DOWNLOADS_DIR, `Forecast_${downloadId}${suffix}`);
            if (fs.existsSync(src)) { fs.copyFileSync(src, dst); copiedCount++; }
        });

        if (copiedCount === 0) {
            return res.status(404).json({ error: 'No current prediction files found to download.' });
        }

        // Insert into database, mapping to user!
        const stmt = db.prepare('INSERT INTO downloads (user_id, forecast_date, download_id) VALUES (?, ?, ?)');
        stmt.run(req.user.id, dateStr, downloadId);

        console.log(`[POST /download-current] Saved ${copiedCount} files as download: ${downloadId} for user ${req.user.id}`);

        res.json({
            success: true,
            downloadId: downloadId,
            filesCopied: copiedCount,
            message: `Prediction saved as download ${downloadId}`
        });
    } catch (err) {
        console.error(err);
        res.status(500).json({ error: err.message });
    }
});

// ═══════════════════════════════════════════════════
// 7. Cache statistics
// ═══════════════════════════════════════════════════
app.get('/cache-stats', async (req, res) => {
    try {
        const archiveFiles = await glob('*', { cwd: ARCHIVES_DIR, absolute: false });
        const downloadFiles = await glob('*', { cwd: DOWNLOADS_DIR, absolute: false });
        let totalSize = 0;
        [...archiveFiles.map(f => path.join(ARCHIVES_DIR, f)), ...downloadFiles.map(f => path.join(DOWNLOADS_DIR, f))].forEach(fp => {
            try { totalSize += fs.statSync(fp).size; } catch (e) { }
        });
        res.json({
            archiveCount: archiveFiles.length,
            downloadCount: downloadFiles.length,
            fileCount: archiveFiles.length + downloadFiles.length,
            totalSizeMB: (totalSize / (1024 * 1024)).toFixed(1),
        });
    } catch (err) {
        res.status(500).json({ error: err.message });
    }
});

// ═══════════════════════════════════════════════════
// 8. POST /predict — Trigger real-time R Prediction Model
// ═══════════════════════════════════════════════════
app.post('/predict', async (req, res) => {
    const targetDate = req.body.date || getTodayString();
    console.log(`[POST /predict] Triggering R model for: ${targetDate}`);

    if (!fs.existsSync(FORECASTS_DIR)) {
        fs.mkdirSync(FORECASTS_DIR, { recursive: true });
    }

    const waterPath = `data/raw/water/water_levels_2026-02-23.csv`;
    const rCommand1 = `cd "${ROOT_DIR}" && Rscript 04_Daily_Forecast_Pipeline.R -d "${targetDate}" -w "${waterPath}"`;

    console.log(`Running: ${rCommand1}`);
    exec(rCommand1, { timeout: 300000 }, (error, stdout, stderr) => {
        console.log(stdout);
        if (stderr) console.error(stderr);

        if (error) {
            return res.status(500).json({ error: "Pipeline failed", details: error.message });
        }

        const expectedTif = path.join(FORECASTS_DIR, `Forecast_${targetDate}.tif`);
        const expectedJson = path.join(FORECASTS_DIR, `Forecast_${targetDate}.geojson`);

        const rCommand2 = `cd "${ROOT_DIR}" && Rscript convert_tif_to_geojson.R "${expectedTif}" "${expectedJson}" && Rscript 05_Visualize_Forecast.R -d "${targetDate}" -o "outputs/daily_forecasts" && Rscript 06_Visualize_Catch_Overlay.R -d "${targetDate}" -o "outputs/daily_forecasts"`;
        console.log(`Generating visual validation maps & vectors: ${rCommand2}`);

        exec(rCommand2, (err2, out2, errSt2) => {
            console.log(out2);
            if (errSt2) console.error(errSt2);

            const expectedPng = path.join(FORECASTS_DIR, `Forecast_${targetDate}.png`);
            if (err2 || !fs.existsSync(expectedPng) || !fs.existsSync(expectedJson)) {
                return res.status(500).json({ error: "Pipeline succeeded but visual map/vector generation failed." });
            }

            console.log(`[POST /predict] Success! Prediction generated for ${targetDate}.`);

            const hasHist = fs.existsSync(path.join(FORECASTS_DIR, `Forecast_${targetDate}_historical_overlay.png`));
            const histGeopath = path.join(FORECASTS_DIR, `Forecast_${targetDate}_historical.geojson`);
            const geojson = fs.existsSync(expectedJson) ? JSON.parse(fs.readFileSync(expectedJson, 'utf8')) : null;
            const histGeojson = fs.existsSync(histGeopath) ? JSON.parse(fs.readFileSync(histGeopath, 'utf8')) : null;
            const generatedAt = fs.statSync(expectedPng).mtime.toISOString();

            res.json({
                date: targetDate,
                source: 'live',
                generatedAt: generatedAt,
                geojson: geojson,
                historicalGeojson: histGeojson,
                predictionUrl: `/maps/Forecast_${targetDate}.png`,
                historicalUrl: hasHist ? `/maps/Forecast_${targetDate}_historical_overlay.png` : null
            });
        });
    });
});

const PORT = process.env.PORT || 3000;
app.listen(PORT, '0.0.0.0', () => {
    console.log(`Python Radar Local Bridge API listening on 0.0.0.0:${PORT}`);
    console.log(`Working Directory: ${ROOT_DIR}`);
    console.log(`Archives: ${ARCHIVES_DIR}`);
    console.log(`Downloads: ${DOWNLOADS_DIR}`);
});
