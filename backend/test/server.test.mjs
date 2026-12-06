import assert from 'node:assert/strict';
import test from 'node:test';
import { createMargenServer } from '../app.mjs';

const ENV = {
  DEEPSEEK_API_KEY: 'test-key',
  DEEPSEEK_BASE_URL: 'https://llm.example/v1',
  DEEPSEEK_MODEL: 'deepseek-test',
  DEEPGRAM_API_KEY: 'deepgram-key',
  DEEPGRAM_VOICE_ES: 'voice-es',
  DEEPGRAM_VOICE_EN: 'voice-en',
};

async function start(t, { fetchImpl = async () => new Response('{}'), env = ENV } = {}) {
  const server = createMargenServer({ fetchImpl, env });
  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
  const base = `http://127.0.0.1:${server.address().port}`;
  t.after(() => new Promise((resolve) => server.close(resolve)));
  return base;
}

function chatResponse(payload, { finish = 'stop' } = {}) {
  return new Response(JSON.stringify({
    choices: [{ message: { content: JSON.stringify(payload) }, finish_reason: finish }],
  }), { status: 200, headers: { 'content-type': 'application/json' } });
}

function post(base, path, body, contentType = 'application/json') {
  return fetch(base + path, {
    method: 'POST',
    headers: { 'content-type': contentType },
    body: typeof body === 'string' ? body : JSON.stringify(body),
  });
}

function longParagraph(seed) {
  return `${seed} ` + 'La lectura atenta permite volver al párrafo y comprobar cada idea. '.repeat(5);
}

test('health, unknown routes and methods', async (t) => {
  const base = await start(t);
  assert.equal((await fetch(`${base}/health`)).status, 200);
  assert.equal((await post(base, '/v1/unknown', {})).status, 404);
  assert.equal((await fetch(`${base}/v1/claro`)).status, 405);
});

test('Claro sends a standard OpenAI-compatible payload without provider extensions', async (t) => {
  const calls = [];
  const base = await start(t, {
    fetchImpl: async (url, init) => {
      calls.push({ url: String(url), init });
      return chatResponse({ text: 'Una versión clara con 7 unidades.' });
    },
  });

  const response = await post(base, '/v1/claro', { paragraph: 'Texto con 7 unidades.' });
  assert.equal(response.status, 200);
  assert.deepEqual(await response.json(), { text: 'Una versión clara con 7 unidades.' });

  assert.equal(calls.length, 1);
  assert.equal(calls[0].url, 'https://llm.example/v1/chat/completions');
  const payload = JSON.parse(calls[0].init.body);
  assert.equal(payload.model, 'deepseek-test');
  assert.equal(payload.thinking, undefined);
  assert.equal(payload.response_format, undefined);
  assert.equal(payload.messages.length, 2);
  assert.equal(calls[0].init.headers.Authorization, 'Bearer test-key');
  assert.deepEqual(JSON.parse(payload.messages[1].content), { paragraph: 'Texto con 7 unidades.' });
});

test('provider credentials are required and never echoed', async (t) => {
  let called = false;
  const base = await start(t, {
    env: { ...ENV, DEEPSEEK_API_KEY: '' },
    fetchImpl: async () => {
      called = true;
      return chatResponse({ text: 'no' });
    },
  });
  const response = await post(base, '/v1/claro', { paragraph: 'Hola.' });
  assert.equal(response.status, 503);
  assert.equal(called, false);
});

test('a missing inference endpoint or model prevents an upstream request', async (t) => {
  for (const field of ['DEEPSEEK_BASE_URL', 'DEEPSEEK_MODEL']) {
    let calls = 0;
    const base = await start(t, {
      env: { ...ENV, [field]: '' },
      fetchImpl: async () => {
        calls++;
        return chatResponse({ text: 'Unexpected call.' });
      },
    });
    assert.equal((await post(base, '/v1/claro', { paragraph: 'Texto local.' })).status, 503);
    assert.equal(calls, 0);
  }
});

test('input validation rejects malformed and oversized requests', async (t) => {
  const base = await start(t);

  assert.equal((await post(base, '/v1/claro', { paragraph: '   ' })).status, 400);
  assert.equal((await post(base, '/v1/claro', 'not json')).status, 400);
  assert.equal((await post(base, '/v1/claro', '{}', 'text/plain')).status, 415);
  const large = { paragraph: 'x'.repeat(70_000) };
  assert.equal((await post(base, '/v1/claro', large)).status, 413);
  assert.equal((await post(base, '/v1/explica', { paragraph: 'Texto', explanation: '' })).status, 400);
});

test('provider failures and timeouts are generic', async (t) => {
  const failing = await start(t, {
    fetchImpl: async () => new Response('secret upstream body', { status: 500 }),
  });
  let response = await post(failing, '/v1/claro', { paragraph: 'Texto.' });
  const body = await response.text();
  assert.equal(response.status, 502);
  assert.equal(body.includes('secret'), false);
  assert.equal(body.includes('test-key'), false);

  const timingOut = await start(t, {
    fetchImpl: async () => {
      const error = new Error('aborted');
      error.name = 'TimeoutError';
      throw error;
    },
  });
  response = await post(timingOut, '/v1/claro', { paragraph: 'Texto.' });
  assert.equal(response.status, 504);
});

test('incomplete or malformed provider responses are rejected', async (t) => {
  const incomplete = await start(t, {
    fetchImpl: async () => chatResponse({ text: 'corte' }, { finish: 'length' }),
  });
  assert.equal((await post(incomplete, '/v1/claro', { paragraph: 'Texto.' })).status, 502);

  const malformed = await start(t, {
    fetchImpl: async () => new Response(JSON.stringify({
      choices: [{ message: { content: 'no es json' }, finish_reason: 'stop' }],
    }), { status: 200 }),
  });
  assert.equal((await post(malformed, '/v1/claro', { paragraph: 'Texto.' })).status, 502);
});

test('Pista returns a short hint', async (t) => {
  const base = await start(t, {
    fetchImpl: async () => chatResponse({ hint: 'Busca la relación causal.' }),
  });
  const response = await post(base, '/v1/pista', { paragraph: 'Porque el agua se calienta.' });
  assert.equal(response.status, 200);
  assert.deepEqual(await response.json(), { hint: 'Busca la relación causal.' });
});

test('Explícate drops citations that are not literal', async (t) => {
  const paragraph = 'La célula usa 7 unidades de energía y respira.';
  const base = await start(t, {
    fetchImpl: async () => chatResponse({
      strengths: ['Mencionas la energía.'],
      gaps: ['Falta la respiración.'],
      citations: [
        { quote: '7 unidades de energía' },
        { quote: 'una cita inventada' },
      ],
    }),
  });

  const response = await post(base, '/v1/explica', {
    paragraph,
    explanation: 'Usa energía.',
  });
  assert.equal(response.status, 200);
  const body = await response.json();
  assert.deepEqual(body.citations, [{ quote: '7 unidades de energía', verified: true }]);
  assert.deepEqual(body.strengths, ['Mencionas la energía.']);
});

test('Explícate rejects an empty analysis', async (t) => {
  const base = await start(t, {
    fetchImpl: async () => chatResponse({ strengths: [], gaps: [], citations: [] }),
  });
  const response = await post(base, '/v1/explica', {
    paragraph: 'La célula usa energía.',
    explanation: 'Usa energía.',
  });
  assert.equal(response.status, 502);
});

function reviewInput() {
  const first = crypto.randomUUID();
  const second = crypto.randomUUID();
  const paragraphs = [
    { id: first, text: longParagraph('La fotosíntesis convierte la luz en energía química.') },
    { id: second, text: longParagraph('El oxígeno se libera durante el proceso.') },
  ];
  return { title: 'Sección de biología', paragraphs, first, second };
}

function validQuestions(first) {
  return {
    questions: [0, 1, 2].map((index) => ({
      prompt: `Pregunta ${index + 1}`,
      options: ['Alternativa A', 'Alternativa B', 'Alternativa C', 'Alternativa D'],
      correctIndex: index % 4,
      sourceParagraphId: first,
      sourceQuote: 'La fotosíntesis convierte la luz',
      explanation: 'La cita aparece en el primer párrafo.',
    })),
  };
}

test('Repaso validates and returns three grounded questions', async (t) => {
  const input = reviewInput();
  const base = await start(t, {
    fetchImpl: async () => chatResponse(validQuestions(input.first)),
  });
  const response = await post(base, '/v1/repaso', { title: input.title, paragraphs: input.paragraphs });
  assert.equal(response.status, 200);
  const body = await response.json();
  assert.equal(body.questions.length, 3);
  assert.equal(body.questions[0].sourceParagraphId, input.first);
});

test('Repaso accepts a multibyte section within the character limit', async (t) => {
  const input = reviewInput();
  const quote = 'La fotosíntesis convierte la luz';
  const paragraphs = Array.from({ length: 40 }, (_, index) => ({
    id: index === 0 ? input.first : crypto.randomUUID(),
    text: index === 0 ? quote.padEnd(590, '文') : '文'.repeat(590),
  }));
  assert.ok(Buffer.byteLength(JSON.stringify({ paragraphs })) > 65_536);
  const base = await start(t, {
    fetchImpl: async () => chatResponse(validQuestions(input.first)),
  });
  const response = await post(base, '/v1/repaso', { title: 'Sección de lectura', paragraphs });
  assert.equal(response.status, 200);
  assert.equal((await response.json()).questions.length, 3);
});

test('Repaso refuses short sections before calling the provider', async (t) => {
  let called = false;
  const base = await start(t, {
    fetchImpl: async () => {
      called = true;
      return chatResponse({ questions: [] });
    },
  });
  const response = await post(base, '/v1/repaso', {
    title: 'Corta',
    paragraphs: [{ id: crypto.randomUUID(), text: 'Muy corto.' }],
  });
  assert.equal(response.status, 422);
  assert.equal((await response.json()).code, 'insufficient_text');
  assert.equal(called, false);
});

test('Repaso rejects foreign paragraph IDs, wrong counts and non-literal quotes', async (t) => {
  const input = reviewInput();

  const foreign = validQuestions(crypto.randomUUID());
  let base = await start(t, { fetchImpl: async () => chatResponse(foreign) });
  let response = await post(base, '/v1/repaso', { title: input.title, paragraphs: input.paragraphs });
  assert.equal(response.status, 502);

  const wrongCount = validQuestions(input.first);
  wrongCount.questions = wrongCount.questions.slice(0, 2);
  base = await start(t, { fetchImpl: async () => chatResponse(wrongCount) });
  response = await post(base, '/v1/repaso', { title: input.title, paragraphs: input.paragraphs });
  assert.equal(response.status, 502);

  const wrongQuote = validQuestions(input.first);
  wrongQuote.questions[0].sourceQuote = 'Una frase que no está en la sección';
  base = await start(t, { fetchImpl: async () => chatResponse(wrongQuote) });
  response = await post(base, '/v1/repaso', { title: input.title, paragraphs: input.paragraphs });
  assert.equal(response.status, 502);

  const duplicate = validQuestions(input.first);
  duplicate.questions[1].prompt = duplicate.questions[0].prompt;
  base = await start(t, { fetchImpl: async () => chatResponse(duplicate) });
  response = await post(base, '/v1/repaso', { title: input.title, paragraphs: input.paragraphs });
  assert.equal(response.status, 502);
});

test('Speech requests Deepgram with only the consented paragraph', async (t) => {
  const calls = [];
  const base = await start(t, {
    fetchImpl: async (url, init) => {
      calls.push({ url: String(url), init });
      return new Response(Buffer.from('ID3audio'), {
        status: 200,
        headers: { 'content-type': 'audio/mpeg' },
      });
    },
  });

  const response = await post(base, '/v1/speech', { paragraph: 'Párrafo breve.', language: 'es' });
  assert.equal(response.status, 200);
  assert.equal(response.headers.get('content-type'), 'audio/mpeg');
  assert.equal(Buffer.from(await response.arrayBuffer()).toString(), 'ID3audio');
  const url = new URL(calls[0].url);
  assert.equal(url.host, 'api.deepgram.com');
  assert.equal(url.searchParams.get('model'), 'voice-es');
  assert.equal(calls[0].init.headers.Authorization, 'Token deepgram-key');
  assert.deepEqual(JSON.parse(calls[0].init.body), { text: 'Párrafo breve.' });
});

test('Speech enforces the Deepgram size limit and configuration', async (t) => {
  const base = await start(t);
  const tooLong = await post(base, '/v1/speech', {
    paragraph: 'a'.repeat(2_001),
    language: 'es',
  });
  assert.equal(tooLong.status, 413);

  const noKey = await start(t, { env: { ...ENV, DEEPGRAM_API_KEY: '' } });
  assert.equal((await post(noKey, '/v1/speech', { paragraph: 'Hola.', language: 'es' })).status, 503);
});

test('Speech rejects non-audio provider responses', async (t) => {
  const base = await start(t, {
    fetchImpl: async () => new Response('not audio', {
      status: 200,
      headers: { 'content-type': 'application/json' },
    }),
  });
  assert.equal((await post(base, '/v1/speech', { paragraph: 'Hola.', language: 'es' })).status, 502);
});
