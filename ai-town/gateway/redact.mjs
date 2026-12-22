// 显示层打码：把明显的密钥 / Token / 密码换成「••••」。采集端发出前打一次，总服务发给浏览器前再打一次。
// 只认明显模式，宁可漏掉少量也不把正常文字打成一片。
const RULES = [
  // 私钥整块
  [/-----BEGIN [A-Z ]*PRIVATE KEY-----[\s\S]*?-----END [A-Z ]*PRIVATE KEY-----/g, '[私钥已隐藏]'],
  // Anthropic / OpenAI 风格
  [/\bs[k]-(?:ant-)?[A-Za-z0-9_\-]{12,}/g, (m) => m.slice(0, 6) + '••••'],
  // GitHub / Slack / Google / AWS / IM
  [/\bgh[pousr]_[A-Za-z0-9]{20,}/g, (m) => m.slice(0, 4) + '••••'],
  [/\bgithub_pat_[A-Za-z0-9_]{20,}/g, 'github_pat_••••'],
  [/\bxox[abposr]-[A-Za-z0-9-]{10,}/g, 'xox•-••••'],
  [/\bAIza[0-9A-Za-z_\-]{30,}/g, 'AIza••••'],
  [/\b(?:AKIA|ASIA)[0-9A-Z]{16}\b/g, 'AKIA••••'],
  [/\b(?:t|u)-g[0-9a-z]{30,}/g, '飞书令牌••••'],
  // JWT
  [/\beyJ[A-Za-z0-9_\-]{8,}\.eyJ[A-Za-z0-9_\-]{8,}\.[A-Za-z0-9_\-]{8,}/g, 'eyJ••••'],
  // Authorization 头
  [/\b(Bearer|Basic|token)\s+[A-Za-z0-9._~+\/=\-]{12,}/gi, '$1 ••••'],
  [/\b(x-api-key|api-key|x-auth-token|authorization|cookie|set-cookie)(["']?\s*[:=]\s*["']?)[^\s"'\\,;}]{8,}/gi, '$1$2••••'],
  // key=value / key: value 形式
  [/\b([A-Za-z0-9_\-]*(?:password|passwd|pwd|secret|token|api[_-]?key|access[_-]?key|private[_-]?key|client[_-]?secret|auth)[A-Za-z0-9_\-]*)(["']?\s*[:=]\s*["']?)([^\s"'\\,;}&<>]{4,})/gi,
    (m, k, sep, v) => (/^(?:\$|\{|<|••••|null|none|true|false|undefined|process\.env)/i.test(v) ? m : `${k}${sep}••••`)],
  // 命令行里的 -p 密码 / --password 密码
  [/(\s--?(?:password|passwd|pass)\s+)(\S{4,})/gi, '$1••••'],
  // URL 里的 user:pass@
  [/(\b[a-z][a-z0-9+.\-]*:\/\/[^\s:\/@]+:)([^\s@\/]{3,})@/gi, '$1••••@'],
];

export function redact(s) {
  if (typeof s !== 'string' || !s) return s;
  let out = s;
  for (const [re, rep] of RULES) out = out.replace(re, rep);
  return out;
}

export function redactMsg(m) {
  if (!m) return m;
  const o = { ...m };
  if (o.text) o.text = redact(o.text);
  if (o.input) o.input = redact(o.input);
  if (o.result) o.result = redact(o.result);
  if (o.summary) o.summary = redact(o.summary);
  return o;
}
