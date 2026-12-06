import express from 'express';
import {maxBytes} from './cv-policy.js';

export function createApp(handler) {
  const app = express();
  app.disable('x-powered-by');
  app.get('/health', (_req, res) => res.json({status: 'ok'}));
  app.all('/cvFiles', express.raw({type: 'application/pdf', limit: maxBytes}), (req, res) => {
    // Firebase Functions supplies rawBody; Express supplies body.
    req.rawBody = req.body;
    return handler(req, res);
  });
  app.use((_req, res) => res.status(404).json({error: 'Endpoint not found.'}));
  app.use((error, _req, res, _next) => {
    res.set('Cache-Control', 'no-store');
    res.status(error.type === 'entity.too.large' ? 413 : 400)
      .json({error: error.type === 'entity.too.large' ? 'Your CV must be 10 MiB or smaller.' : 'Invalid request body.'});
  });
  return app;
}
