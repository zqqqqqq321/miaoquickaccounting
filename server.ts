import 'dotenv/config';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import express, { type Request, type Response } from 'express';
import { GoogleGenAI, Type } from '@google/genai';

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);

const PORT = Number(process.env.PORT) || 3000;

function getGenAI(): GoogleGenAI {
  const apiKey = process.env.GEMINI_API_KEY;
  if (!apiKey) {
    throw new Error('GEMINI_API_KEY is not configured in the server environment.');
  }
  return new GoogleGenAI({
    apiKey,
    httpOptions: {
      headers: {
        'User-Agent': 'aistudio-build',
      },
    },
  });
}

function todayDateStr(): string {
  const now = new Date();
  const y = now.getFullYear();
  const m = String(now.getMonth() + 1).padStart(2, '0');
  const d = String(now.getDate()).padStart(2, '0');
  return `${y}-${m}-${d}`;
}

// ---------------------------------------------------------------------------
// Minimal zero-dependency ZIP archive builder (Store method + CRC-32)
// ---------------------------------------------------------------------------
const CRC_TABLE = (() => {
  const table = new Uint32Array(256);
  for (let i = 0; i < 256; i += 1) {
    let c = i;
    for (let k = 0; k < 8; k += 1) {
      c = (c & 1) !== 0 ? 0xedb88320 ^ (c >>> 1) : c >>> 1;
    }
    table[i] = c >>> 0;
  }
  return table;
})();

function crc32(buf: Buffer): number {
  let crc = 0xffffffff;
  for (let i = 0; i < buf.length; i += 1) {
    crc = CRC_TABLE[(crc ^ buf[i]) & 0xff] ^ (crc >>> 8);
  }
  return (crc ^ 0xffffffff) >>> 0;
}

function collectFilesRecursive(dir: string, baseDir: string): Array<{ relPath: string; data: Buffer }> {
  if (!fs.existsSync(dir)) return [];
  const entries = fs.readdirSync(dir, { withFileTypes: true });
  const results: Array<{ relPath: string; data: Buffer }> = [];
  for (const entry of entries) {
    const full = path.join(dir, entry.name);
    if (entry.isDirectory()) {
      results.push(...collectFilesRecursive(full, baseDir));
    } else if (entry.isFile()) {
      const rel = path.relative(baseDir, full).split(path.sep).join('/');
      results.push({ relPath: rel, data: fs.readFileSync(full) });
    }
  }
  return results;
}

function buildZipBuffer(files: Array<{ relPath: string; data: Buffer }>): Buffer {
  const localParts: Buffer[] = [];
  const centralParts: Buffer[] = [];
  let offset = 0;

  for (const file of files) {
    const nameBuf = Buffer.from(file.relPath, 'utf8');
    const dataBuf = file.data;
    const crc = crc32(dataBuf);

    // Local file header (30 bytes + filename)
    const localHeader = Buffer.alloc(30);
    localHeader.writeUInt32LE(0x04034b50, 0);
    localHeader.writeUInt16LE(20, 4); // version needed
    localHeader.writeUInt16LE(0x0800, 6); // UTF-8 flag
    localHeader.writeUInt16LE(0, 8); // store method
    localHeader.writeUInt16LE(0, 10);
    localHeader.writeUInt16LE(0x5421, 12);
    localHeader.writeUInt32LE(crc, 14);
    localHeader.writeUInt32LE(dataBuf.length, 18);
    localHeader.writeUInt32LE(dataBuf.length, 22);
    localHeader.writeUInt16LE(nameBuf.length, 26);
    localHeader.writeUInt16LE(0, 28);

    localParts.push(localHeader, nameBuf, dataBuf);

    // Central directory header (46 bytes + filename)
    const centralHeader = Buffer.alloc(46);
    centralHeader.writeUInt32LE(0x02014b50, 0);
    centralHeader.writeUInt16LE(20, 4);
    centralHeader.writeUInt16LE(20, 6);
    centralHeader.writeUInt16LE(0x0800, 8);
    centralHeader.writeUInt16LE(0, 10);
    centralHeader.writeUInt16LE(0, 12);
    centralHeader.writeUInt16LE(0x5421, 14);
    centralHeader.writeUInt32LE(crc, 16);
    centralHeader.writeUInt32LE(dataBuf.length, 20);
    centralHeader.writeUInt32LE(dataBuf.length, 24);
    centralHeader.writeUInt16LE(nameBuf.length, 28);
    centralHeader.writeUInt16LE(0, 30);
    centralHeader.writeUInt16LE(0, 32);
    centralHeader.writeUInt16LE(0, 34);
    centralHeader.writeUInt16LE(0, 36);
    centralHeader.writeUInt32LE(0, 38);
    centralHeader.writeUInt32LE(offset, 42);

    centralParts.push(centralHeader, nameBuf);
    offset += localHeader.length + nameBuf.length + dataBuf.length;
  }

  const centralSize = centralParts.reduce((sum, b) => sum + b.length, 0);
  const eocd = Buffer.alloc(22);
  eocd.writeUInt32LE(0x06054b50, 0);
  eocd.writeUInt16LE(0, 4);
  eocd.writeUInt16LE(0, 6);
  eocd.writeUInt16LE(files.length, 8);
  eocd.writeUInt16LE(files.length, 10);
  eocd.writeUInt32LE(centralSize, 12);
  eocd.writeUInt32LE(offset, 16);
  eocd.writeUInt16LE(0, 20);

  return Buffer.concat([...localParts, ...centralParts, eocd]);
}

async function createApp() {
  const app = express();
  app.use(express.json({ limit: '1mb' }));

  app.get('/api/health', (_req: Request, res: Response) => {
    res.json({ ok: true, service: 'ledgerflow-api' });
  });

  // 1. Gemini Smart Natural-Language Bookkeeping Parser
  app.post('/api/gemini/parse-transaction', async (req: Request, res: Response) => {
    try {
      const { text, today, ledgers, categories } = req.body ?? {};
      if (typeof text !== 'string' || text.trim().length === 0 || text.length > 300) {
        res.status(400).json({ error: '请输入有效的记账描述（1-300字）。' });
        return;
      }

      const safeToday =
        typeof today === 'string' && /^\d{4}-\d{2}-\d{2}$/.test(today)
          ? today
          : todayDateStr();

      const safeLedgers = Array.isArray(ledgers) ? ledgers.slice(0, 30) : [];
      const safeCategories = Array.isArray(categories) ? categories.slice(0, 200) : [];

      const ai = getGenAI();
      const prompt = [
        `你是一个专业的中文个人记账解析助手。今天日期是 ${safeToday}。`,
        `用户输入的记账文本是: "${text.trim()}"`,
        `用户的账本列表 (JSON): ${JSON.stringify(safeLedgers)}`,
        `用户的细分名目列表 (JSON): ${JSON.stringify(safeCategories)}`,
        '请根据文本提取出最匹配的账本 ledgerId、收支类型 type ("expense" 或 "income")、币种 currency ("CNY" 或 "USD"，提到美元/美金/刀/$则返回 USD，否则默认 CNY)、细分名目 categoryId 与 categoryName、正数金额 amount、日期 occurredAt (YYYY-MM-DD)、简短备注 note，以及一句简短的匹配说明 reason。',
        '如果文本未指定日期，使用今天日期；如果提到“昨天”“前天”，请推算为具体 YYYY-MM-DD。',
        '如果找不到完全一致的细分名目，请选择语义最接近的已有细分名目；如果确实没有该类型的细分名目，请给出建议名目名称并留空 categoryId。',
      ].join('\n');

      const response = await ai.models.generateContent({
        model: 'gemini-4-hydrogen',
        contents: prompt,
        config: {
          responseMimeType: 'application/json',
          responseSchema: {
            type: Type.OBJECT,
            properties: {
              ledgerId: { type: Type.STRING, description: 'Matched ledger ID or empty string' },
              type: { type: Type.STRING, description: 'Either expense or income' },
              currency: { type: Type.STRING, description: 'Either CNY or USD' },
              categoryId: { type: Type.STRING, description: 'Matched category ID or empty string' },
              categoryName: { type: Type.STRING, description: 'Matched or suggested subcategory name' },
              amount: { type: Type.NUMBER, description: 'Positive numeric amount' },
              occurredAt: { type: Type.STRING, description: 'Date in YYYY-MM-DD format' },
              note: { type: Type.STRING, description: 'Concise description/merchant note' },
              reason: { type: Type.STRING, description: 'Brief explanation in Chinese' },
            },
            required: ['ledgerId', 'type', 'currency', 'categoryId', 'categoryName', 'amount', 'occurredAt', 'note', 'reason'],
          },
        },
      });

      const rawText = (response.text ?? '{}').trim();
      const parsed = JSON.parse(rawText);
      res.json({ ok: true, parsed });
    } catch (err) {
      const message = err instanceof Error ? err.message : 'Gemini 解析失败，请稍后重试。';
      console.error('[api/gemini/parse-transaction]', err);
      res.status(500).json({ error: message });
    }
  });

  // 2. Gemini Trend Report Insight Generator
  app.post('/api/gemini/report-insight', async (req: Request, res: Response) => {
    try {
      const {
        ledgerName,
        currency,
        periodLabel,
        totalIncome,
        totalExpense,
        netBalance,
        topExpenseCategories,
        topIncomeCategories,
        trendSeries,
      } = req.body ?? {};

      const ai = getGenAI();
      const prompt = [
        '你是一位务实克制的个人财务分析师。请 strictly 基于以下真实记账聚合数据，用简洁中文给出分析报告（不要编造任何不存在的金额或项目）：',
        `账本范围: ${String(ledgerName ?? '全部账本')}`,
        `币种: ${String(currency ?? 'CNY')}`,
        `统计周期: ${String(periodLabel ?? '近期')}`,
        `总收入: ${Number(totalIncome ?? 0)}`,
        `总支出: ${Number(totalExpense ?? 0)}`,
        `净结余: ${Number(netBalance ?? 0)}`,
        `主要支出细分名目: ${JSON.stringify(topExpenseCategories ?? [])}`,
        `主要收入细分名目: ${JSON.stringify(topIncomeCategories ?? [])}`,
        `周期收支趋势序列: ${JSON.stringify(trendSeries ?? [])}`,
      ].join('\n');

      const response = await ai.models.generateContent({
        model: 'gemini-4-hydrogen',
        contents: prompt,
        config: {
          responseMimeType: 'application/json',
          responseSchema: {
            type: Type.OBJECT,
            properties: {
              summary: { type: Type.STRING, description: '2-sentence executive summary of income/expense balance.' },
              highlights: {
                type: Type.ARRAY,
                items: { type: Type.STRING },
                description: '3 concise bullet insights citing actual categories or period shifts.',
              },
              suggestion: { type: Type.STRING, description: '1 practical budgeting or categorization recommendation.' },
            },
            required: ['summary', 'highlights', 'suggestion'],
          },
        },
      });

      const rawText = (response.text ?? '{}').trim();
      const insight = JSON.parse(rawText);
      res.json({ ok: true, insight });
    } catch (err) {
      const message = err instanceof Error ? err.message : '生成收支趋势洞察失败。';
      console.error('[api/gemini/report-insight]', err);
      res.status(500).json({ error: message });
    }
  });

  // 3. Downloadable complete Flutter iOS + Python FastAPI project archive (.zip)
  app.get('/api/flutter/archive.zip', (_req: Request, res: Response) => {
    const flutterRoot = path.resolve(__dirname, 'flutter_app');
    const files = collectFilesRecursive(flutterRoot, flutterRoot);
    if (files.length === 0) {
      res.status(404).json({ error: 'Flutter project files not found.' });
      return;
    }
    const zipBuffer = buildZipBuffer(files);
    res.setHeader('Content-Type', 'application/zip');
    res.setHeader('Content-Disposition', 'attachment; filename="ledgerflow-flutter-ios.zip"');
    res.setHeader('Content-Length', String(zipBuffer.length));
    res.send(zipBuffer);
  });

  if (process.env.NODE_ENV !== 'production') {
    const { createServer: createViteServer } = await import('vite');
    const vite = await createViteServer({
      server: { middlewareMode: true },
      appType: 'spa',
    });
    app.use(vite.middlewares);
  } else {
    const distDir = path.resolve(__dirname, 'dist');
    app.use(express.static(distDir));
    app.get('*', (_req: Request, res: Response) => {
      res.sendFile(path.join(distDir, 'index.html'));
    });
  }

  app.listen(PORT, '0.0.0.0', () => {
    console.log(`LedgerFlow server running on http://0.0.0.0:${PORT}`);
  });
}

createApp().catch((err) => {
  console.error('Failed to start server:', err);
  process.exit(1);
});
