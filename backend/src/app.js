const express = require('express');
const cors = require('cors');

const app = express();

const partyRoutes = require('./routes/party.routes');
const jobRoutes = require('./routes/job.routes');
const fabricRoutes = require('./routes/fabric.routes');
const machineRoutes = require('./routes/machine.routes');
const yarnRoutes = require('./routes/yarn.routes');
const yarnReceiptRoutes = require('./routes/yarn_receipt.routes');
const jobMaterialRoutes = require('./routes/job_material.routes');
const reportRoutes = require('./routes/reports.routes');
const dispatchRoutes = require('./routes/dispatch.routes');
const samplingRoutes = require('./routes/sampling.routes');
const designRoutes = require('./routes/design.routes');
const fabricSalesRoutes = require('./routes/fabric_sales.routes');
const needleRoutes = require('./routes/needle.routes');
const authRoutes = require('./routes/auth.routes');
const taskRoutes = require('./routes/tasks.routes');
const { authenticate } = require('./middleware/auth');
const deviceTelemetryRoutes = require('./routes/device-telemetry.routes');

const allowedOrigins = new Set(
  (process.env.CORS_ORIGINS || 'http://localhost:3000,http:192.168.4.3:3000,http://127.0.0.1:3000,http://192.168.1.69:3000,http://192.168.29.6:3000')
    .split(',')
    .map(origin => origin.trim())
    .filter(Boolean)
);                               
app.use('/api/device-telemetry', deviceTelemetryRoutes);
app.use(cors({
  origin(origin, callback) {
    if (!origin || allowedOrigins.has(origin)) return callback(null, true);
    return callback(new Error('Origin is not allowed by CORS'));
  },
}));
app.use((req, res, next) => {
  const isDesignUpload = req.method === 'POST' && /^\/api\/designs\/?$/.test(req.path);
  express.json({ limit: isDesignUpload ? '40mb' : '1mb' })(req, res, next);
});

app.get('/api/health', (req, res) => {
  res.json({
    success: true,
    service: 'BBJOMS Backend',
    status: 'healthy',
    serverTime: new Date().toISOString(),
  });
});

app.get('/api/health/database', async (req, res) => {
  try {
    const { testDatabaseConnection } = require('./db');

    const result = await testDatabaseConnection();

    res.json({
      success: true,
      database: 'connected',
      time: result.time,
    });
  } catch (error) {
    console.error(
      'Database health check failed:',
      error
    );

    res.status(500).json({
      success: false,
      database: 'disconnected',
      error: 'Database connection failed',
    });
  }
});

app.use('/api/auth', authRoutes.router);
app.use('/api/admin', authRoutes.adminRouter);
app.use('/api', authenticate);

app.use('/api/parties', partyRoutes);
app.use('/api/jobs', jobRoutes);
app.use('/api/job-materials', jobMaterialRoutes);
app.use('/api/reports', reportRoutes);
app.use('/api/fabrics', fabricRoutes);
app.use('/api/machines', machineRoutes);
app.use('/api/yarns', yarnRoutes);
app.use('/api/yarn-receipts', yarnReceiptRoutes);
app.use('/api/dispatch', dispatchRoutes);
app.use('/api/samplings', samplingRoutes);
app.use('/api/designs', designRoutes);
app.use('/api/fabric-sales', fabricSalesRoutes);
app.use('/api/needles', needleRoutes);
app.use('/api/tasks', taskRoutes);

module.exports = app;
