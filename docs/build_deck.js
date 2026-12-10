const path = require("path");
const pptxgen = require("pptxgenjs");
const React = require("react");
const ReactDOMServer = require("react-dom/server");
const sharp = require("sharp");
const fa = require("react-icons/fa");
const si = require("react-icons/si");
const { applyTheme } = require(
  "C:/Users/Yehia Hesham/.claude/skills/synced/f75615d3-d09e-49a3-9cf0-f2d13ed3d578_f4823cba-0c5c-4223-88f4-890b5fcfefc3/pptx/scripts/apply_theme.js"
);

const OUT = process.argv[2];

// ---------- Theme (AWS service-category palette) ----------
const THEME = {
  name: "AWS Architecture",
  headFontFace: "Calibri",
  bodyFontFace: "Calibri",
  colors: {
    dk1: "16202C", // ink / dark background
    lt1: "FFFFFF",
    dk2: "5B6B7E", // muted slate (captions, arrows)
    lt2: "F1F4F8", // panels
    accent1: "ED7100", // compute (Lambda)
    accent2: "6B8F12", // storage (S3)
    accent3: "01A88D", // AI / ML (AgentCore, Bedrock)
    accent4: "DD344C", // security
    accent5: "E7157B", // integration / management
    accent6: "844FBA", // Terraform
    hlink: "01A88D",
    folHlink: "844FBA",
  },
};

const pres = new pptxgen();
pres.layout = "LAYOUT_WIDE"; // 13.333 x 7.5
pres.theme = { headFontFace: THEME.headFontFace, bodyFontFace: THEME.bodyFontFace };
pres.title = "IT Helpdesk AI Harness - AWS Architecture";
const C = pres.SchemeColor;

const CAT = {
  compute: C.accent1,
  storage: C.accent2,
  ai: C.accent3,
  security: C.accent4,
  integration: C.accent5,
  terraform: C.accent6,
  external: C.text2,
};

// ---------- Icons ----------
async function icon(Comp, color = "#FFFFFF") {
  const svg = ReactDOMServer.renderToStaticMarkup(
    React.createElement(Comp, { color, size: 256 })
  );
  const buf = await sharp(Buffer.from(svg)).resize(256, 256).png().toBuffer();
  return "image/png;base64," + buf.toString("base64");
}

const fs = require("fs");
const AWS_DIR = path.join(__dirname, "aws_svg");
async function awsIcon(name) {
  const svg = fs.readFileSync(path.join(AWS_DIR, name + ".svg"));
  const buf = await sharp(svg, { density: 600 }).resize(256, 256, { fit: "contain",
    background: { r: 0, g: 0, b: 0, alpha: 0 } }).png().toBuffer();
  return "image/png;base64," + buf.toString("base64");
}

// ---------- Layouts ----------
pres.defineSlideMaster({
  title: "TITLE_DARK",
  background: { color: C.text1 },
  objects: [
    { placeholder: { options: { name: "title", type: "title", x: 0.8, y: 2.0, w: 11.7, h: 1.4,
      fontSize: 44, bold: true, color: C.background1, valign: "bottom", align: "left", margin: 0 }, text: "" } },
    { placeholder: { options: { name: "body", type: "body", x: 0.8, y: 3.55, w: 11.7, h: 1.0,
      fontSize: 18, color: C.background2, valign: "top", margin: 0 }, text: "" } },
  ],
});

pres.defineSlideMaster({
  title: "CONTENT",
  background: { color: C.background1 },
  margin: [0.3, 0.5, 0.5, 0.5],
  slideNumber: { x: 12.35, y: 7.05, w: 0.5, h: 0.3, fontSize: 10, color: C.text2, align: "right" },
  objects: [
    { placeholder: { options: { name: "title", type: "title", x: 0.45, y: 0.3, w: 12.4, h: 0.75,
      fontSize: 32, bold: true, color: C.text1, valign: "middle", align: "left", margin: 0 }, text: "" } },
    { text: { text: "IT Helpdesk AI Harness · AWS architecture",
      options: { x: 0.45, y: 7.05, w: 6, h: 0.3, fontSize: 10, color: C.text2, margin: 0 } } },
  ],
});

// ---------- Drawing helpers ----------
function shadow() {
  return { type: "outer", color: THEME.colors.dk1, opacity: 0.12, blur: 4, offset: 1.5, angle: 90 };
}

function card(s, o) {
  const { x, y, w, h = 0.85, ic, color, name, cap, id, nameH = 0.48, capIndent = false } = o; // o.aws = official icon
  s.addShape(pres.shapes.ROUNDED_RECTANGLE, {
    x, y, w, h, rectRadius: 0.08, fill: { color: C.background1 },
    line: { color: C.text2, width: 0.75, transparency: 70 }, shadow: shadow(), objectName: id + "-card",
  });
  if (o.aws) {
    s.addImage({ data: o.aws, x: x + 0.1, y: y + 0.08, w: 0.4, h: 0.4, objectName: id + "-icon",
      altText: (o.alt || name) + " icon" });
  } else {
    s.addShape(pres.shapes.ROUNDED_RECTANGLE, { x: x + 0.1, y: y + 0.08, w: 0.4, h: 0.4, rectRadius: 0.04,
      fill: { color }, line: { type: "none" }, objectName: id + "-icon-bg" });
    s.addImage({ data: ic, x: x + 0.19, y: y + 0.17, w: 0.22, h: 0.22, objectName: id + "-icon",
      altText: (o.alt || name) + " icon" });
  }
  s.addText(name, { x: x + 0.55, y: y + 0.05, w: w - 0.6, h: nameH, fontSize: 11, bold: true,
    color: C.text1, valign: "middle", margin: 0, isTextBox: true, objectName: id + "-name" });
  const cx0 = capIndent ? x + 0.55 : x + 0.1;
  if (cap) s.addText(cap, { x: cx0, y: y + 0.05 + nameH, w: w - (cx0 - x) - 0.1, h: 0.27, fontSize: 10,
    color: C.text2, valign: "middle", margin: 0, isTextBox: true, objectName: id + "-cap" });
}

function arrow(s, x1, y1, x2, y2, o = {}) {
  const line = { color: C.text2, width: 1.25 };
  if (o.dash) line.dashType = "dash";
  const both = o.both;
  if (y1 === y2) {
    const fwd = x2 > x1;
    line[fwd ? "endArrowType" : "beginArrowType"] = "triangle";
    if (both) line[fwd ? "beginArrowType" : "endArrowType"] = "triangle";
    s.addShape(pres.shapes.LINE, { x: Math.min(x1, x2), y: y1, w: Math.abs(x2 - x1), h: 0, line,
      objectName: o.id || "arrow" });
  } else {
    const fwd = y2 > y1;
    line[fwd ? "endArrowType" : "beginArrowType"] = "triangle";
    if (both) line[fwd ? "beginArrowType" : "endArrowType"] = "triangle";
    s.addShape(pres.shapes.LINE, { x: x1, y: Math.min(y1, y2), w: 0, h: Math.abs(y2 - y1), line,
      objectName: o.id || "arrow" });
  }
}

function badge(s, cx, cy, n) {
  const d = 0.3;
  s.addShape(pres.shapes.OVAL, { x: cx - d / 2, y: cy - d / 2, w: d, h: d, fill: { color: C.text1 },
    line: { color: C.background1, width: 1 }, objectName: "step-" + n });
  s.addText(String(n), { x: cx - d / 2, y: cy - d / 2, w: d, h: d, fontSize: 10, bold: true,
    color: C.background1, align: "center", valign: "middle", margin: 0, isTextBox: true,
    objectName: "step-" + n + "-num" });
}

function label(s, text, x, y, w, o = {}) {
  s.addText(text, { x, y, w, h: o.h || 0.28, fontSize: o.size || 10, bold: !!o.bold,
    color: o.color || C.text2, margin: 0, valign: "middle", align: o.align || "left",
    isTextBox: true, objectName: o.id || "label" });
}

(async () => {
  const I = {};
  const want = {
    user: fa.FaUser, ui: fa.FaDesktop, s3: fa.FaDatabase, kb: fa.FaBook, lambda: fa.FaBolt,
    harness: fa.FaRobot, model: fa.FaBrain, gateway: fa.FaNetworkWired, cw: fa.FaChartLine,
    key: fa.FaKey, sns: fa.FaBell, jira: fa.FaTicketAlt, mail: fa.FaEnvelope, folder: fa.FaFolderOpen,
    file: fa.FaFileAlt, cubes: fa.FaCubes, lock: fa.FaLock, shield: fa.FaUserShield, tags: fa.FaTags,
    sliders: fa.FaSlidersH, code: fa.FaCode, pdf: fa.FaFilePdf, tf: si.SiTerraform, cloud: fa.FaCloud,
  };
  for (const [k, v] of Object.entries(want)) I[k] = await icon(v);
  I.jiraLogo = await icon(si.SiJira, "#FFFFFF");
  I.gemini = await icon(si.SiGooglegemini, "#4285F4");
  const A = {};
  for (const n of ["user", "client", "s3", "bucket", "bedrock", "agentcore", "lambda", "cloudwatch", "secrets",
    "sns", "email", "kms", "iam", "doc", "json", "code", "param", "awscloud", "cognito"]) A[n] = await awsIcon(n);

  // ======================= Slide 1: Title =======================
  pres.addSection({ title: "Overview" });
  const s1 = pres.addSlide({ masterName: "TITLE_DARK", sectionTitle: "Overview" });
  s1.addText("IT Helpdesk AI Harness on AWS", { placeholder: "title" });
  s1.addText("Architecture map · Terraform-managed AgentCore Harness, Gateway and Bedrock Knowledge Base",
    { placeholder: "body" });
  const legend = [
    ["AWS Lambda", A.lambda], ["Amazon S3", A.s3], ["Amazon Bedrock", A.bedrock],
    ["Bedrock AgentCore", A.agentcore], ["Secrets Manager", A.secrets], ["Amazon SNS", A.sns],
  ];
  legend.forEach(([t, ic], i) => {
    const x = 0.8 + i * 1.95, y = 5.6;
    s1.addImage({ data: ic, x, y, w: 0.42, h: 0.42, objectName: "legend-" + i + "-icon", altText: t + " icon" });
    s1.addText(t, { x: x + 0.52, y, w: 1.4, h: 0.42, fontSize: 12, color: C.background1, margin: 0,
      valign: "middle", isTextBox: true, objectName: "legend-" + i + "-text" });
  });
  s1.addText("Icons: official AWS Architecture Icons (Jan 2026 set)", { x: 0.8, y: 5.15, w: 6, h: 0.3, fontSize: 11,
    color: C.background2, italic: true, margin: 0, isTextBox: true, objectName: "legend-caption" });
  s1.addNotes("Architecture for the IT Service Desk agent. Everything is provisioned by Terraform with remote state; " +
    "the knowledge-base documents and SKILL.md live in S3 and are read by the harness at runtime.");

  // ======================= Slide 2: Runtime map =======================
  pres.addSection({ title: "Architecture" });
  const s2 = pres.addSlide({ masterName: "CONTENT", sectionTitle: "Architecture" });
  s2.addText("Runtime architecture map", { placeholder: "title" });

  const R1 = 1.75, R2 = 3.4, R3 = 5.05, H = 0.85, TRACK = 6.15;
  const m = (r) => r + H / 2;
  const LX = 0.45, LW = 1.6;                 // outside AWS (left)
  const BX = 2.3, BY = 1.25, BW = 8.6, BH = 5.7; // AWS boundary
  const c1 = 2.6, w1 = 1.65, c2 = 4.75, w2 = 1.8, c3 = 7.05, w3 = 1.6, c4 = 9.15, w4 = 1.5;
  const RX = 11.2, RW = 1.65;                // outside AWS (right)

  s2.addShape(pres.shapes.RECTANGLE, { x: BX, y: BY, w: BW, h: BH, fill: { color: C.background2 },
    line: { color: C.text1, width: 1 }, objectName: "aws-boundary" });
  s2.addImage({ data: A.awscloud, x: BX, y: BY, w: 0.4, h: 0.4, objectName: "aws-cloud-icon", altText: "AWS Cloud group" });
  label(s2, "AWS Cloud  ·  region = var.region  ·  numbers = request flow (next slide)", BX + 0.5, BY + 0.06, 6.2,
    { bold: true, color: C.text1, size: 11, id: "aws-label" });
  s2.addShape(pres.shapes.LINE, { x: 8.2, y: BY + 0.23, w: 0.4, h: 0, line: { color: C.text2, width: 1.25 },
    objectName: "legend-solid" });
  label(s2, "call", 8.65, BY + 0.09, 0.5, { id: "legend-solid-text" });
  s2.addShape(pres.shapes.LINE, { x: 9.2, y: BY + 0.23, w: 0.4, h: 0,
    line: { color: C.text2, width: 1.25, dashType: "dash" }, objectName: "legend-dash" });
  label(s2, "background", 9.65, BY + 0.09, 1.1, { id: "legend-dash-text" });

  label(s2, "Outside AWS", LX, BY + 0.09, LW, { bold: true, color: C.text1, size: 11, id: "left-label" });
  label(s2, "External SaaS", RX, BY + 0.09, RW, { bold: true, color: C.text1, size: 11, id: "right-label" });

  card(s2, { id: "user", x: LX, y: R2, w: LW, aws: A.user, name: "Employee", cap: "asks an IT question" });
  card(s2, { id: "ui", x: LX, y: R3, w: LW, aws: A.client, name: "Streamlit UI", cap: "Cognito sign-in" });
  card(s2, { id: "s3", x: c1, y: R1, w: w1, aws: A.s3, name: "S3 artifacts bucket", cap: "kb/ · skills/" });
  card(s2, { id: "kb", x: c1, y: R2, w: w1, aws: A.bedrock, name: "Bedrock Knowledge Base", cap: "S3 Vectors index" });
  card(s2, { id: "invoke", x: c1, y: R3, w: w1, aws: A.lambda, name: "Invoke Lambda", cap: "env: HARNESS_ARN" });

  const hy = R1, hh = R3 + H - R1;
  s2.addShape(pres.shapes.ROUNDED_RECTANGLE, { x: c2, y: hy, w: w2, h: hh, rectRadius: 0.1,
    fill: { color: C.background1 }, line: { color: CAT.ai, width: 1.5 }, shadow: shadow(), objectName: "harness-card" });
  s2.addImage({ data: A.agentcore, x: c2 + 0.12, y: hy + 0.12, w: 0.46, h: 0.46, objectName: "harness-icon",
    altText: "Amazon Bedrock AgentCore icon" });
  s2.addText("AgentCore Harness", { x: c2 + 0.64, y: hy + 0.08, w: w2 - 0.7, h: 0.52, fontSize: 12, bold: true,
    color: C.text1, margin: 0, valign: "middle", isTextBox: true, objectName: "harness-name" });
  const chips = ["Model · Gemini API", "System prompt", "Skill · SKILL.md", "Identity · key + OAuth", "Gateway tools · MCP"];
  chips.forEach((t, i) => {
    const y = hy + 0.75 + i * 0.66;
    s2.addShape(pres.shapes.ROUNDED_RECTANGLE, { x: c2 + 0.12, y, w: w2 - 0.24, h: 0.5, rectRadius: 0.06,
      fill: { color: C.background2 }, line: { type: "none" }, objectName: "harness-chip-" + i });
    s2.addText(t, { x: c2 + 0.22, y, w: w2 - 0.44, h: 0.5, fontSize: 10.5, color: C.text1, margin: 0,
      valign: "middle", isTextBox: true, objectName: "harness-chip-" + i + "-text" });
  });

  card(s2, { id: "model", x: c3, y: R1, w: w3, ic: I.gemini, color: C.background1, alt: "Google Gemini", name: "Google Gemini", cap: "direct API · key" });
  card(s2, { id: "gateway", x: c3, y: R2, w: w3, aws: A.agentcore, name: "AgentCore Gateway", cap: "MCP · CUSTOM_JWT" });
  card(s2, { id: "cognito", x: c3, y: R3, w: w3, aws: A.cognito, name: "Amazon Cognito", cap: "user + identity pool" });
  card(s2, { id: "secrets", x: c4, y: R1, w: w4, aws: A.secrets, name: "Secrets Manager", cap: "Jira API token" });
  card(s2, { id: "jiralambda", x: c4, y: R2, w: w4, aws: A.lambda, name: "Jira Tool Lambda", cap: "env: SECRET_ARN" });
  card(s2, { id: "sns", x: c4, y: R3, w: w4, aws: A.sns, name: "SNS topic", cap: "new-ticket alerts" });
  card(s2, { id: "jira", x: RX, y: R2, w: RW, ic: I.jiraLogo, color: C.text2, alt: "Jira", name: "Jira Cloud", cap: "REST API v3" });
  card(s2, { id: "email", x: RX, y: R3, w: RW, aws: A.email, name: "Email", cap: "IT team subscribers" });

  const lcx = LX + LW / 2, c1x = c1 + w1 / 2, c3x = c3 + w3 / 2, c4x = c4 + w4 / 2;
  const gap12 = (c1 + w1 + c2) / 2, gap23 = (c2 + w2 + c3) / 2;
  arrow(s2, lcx, R2 + H, lcx, R3, { id: "a1" }); badge(s2, lcx, (R2 + H + R3) / 2, 1);
  // 2: UI <-> Cognito along the bottom track
  arrow(s2, lcx, TRACK, lcx, R3 + H, { id: "a2-up-ui" });
  s2.addShape(pres.shapes.LINE, { x: lcx, y: TRACK, w: c3x - lcx, h: 0, line: { color: C.text2, width: 1.25 },
    objectName: "a2-track" });
  arrow(s2, c3x, TRACK, c3x, R3 + H, { id: "a2-up-cognito" });
  badge(s2, gap12, TRACK, 2);
  arrow(s2, LX + LW, m(R3), c1, m(R3), { id: "a3" }); badge(s2, (LX + LW + c1) / 2, m(R3), 3);
  arrow(s2, c1 + w1, m(R3), c2, m(R3), { id: "a4" }); badge(s2, gap12, m(R3), 4);
  arrow(s2, c1 + w1, m(R1), c2, m(R1), { id: "a5" }); badge(s2, gap12, m(R1), 5);
  arrow(s2, c2, m(R2), c1 + w1, m(R2), { id: "a6" }); badge(s2, gap12, m(R2), 6);
  arrow(s2, c2 + w2, m(R1), c3, m(R1), { id: "a7" }); badge(s2, gap23, m(R1), 7);
  arrow(s2, c2 + w2, m(R3), c3, m(R3), { id: "a8" }); badge(s2, gap23, m(R3), 8);
  arrow(s2, c2 + w2, m(R2), c3, m(R2), { id: "a9" }); badge(s2, gap23, m(R2), 9);
  arrow(s2, c3 + w3, m(R2), c4, m(R2), { id: "a10" }); badge(s2, (c3 + w3 + c4) / 2, m(R2), 10);
  arrow(s2, c4 + w4, m(R2), RX, m(R2), { id: "a11" }); badge(s2, (c4 + w4 + RX) / 2, m(R2), 11);
  arrow(s2, c4x, R2 + H, c4x, R3, { id: "a12" }); badge(s2, c4x, (R2 + H + R3) / 2, 12);
  arrow(s2, c4 + w4, m(R3), RX, m(R3), { id: "a-sns-email" });
  // background flows
  arrow(s2, c1x, R1 + H, c1x, R2, { dash: true, id: "a-ingest" });
  label(s2, "ingest", c1x + 0.1, (R1 + H + R2) / 2 - 0.14, 0.7, { id: "ingest-label" });
  arrow(s2, c4x, R1 + H, c4x, R2, { dash: true, id: "a-token" });
  label(s2, "read token", c4x + 0.1, (R1 + H + R2) / 2 - 0.14, 0.75, { id: "token-label" });
  arrow(s2, c3x, R3, c3x, R2 + H, { dash: true, id: "a-jwks" });
  label(s2, "verify JWT", c3x + 0.1, (R2 + H + R3) / 2 - 0.14, 0.75, { id: "jwks-label" });

  const strip = [[A.iam, "IAM · least privilege", true], [A.secrets, "Write-only secrets", true],
    [A.cloudwatch, "CloudWatch · logs", true], [I.tags, "default_tags", false]];
  strip.forEach(([ic, t, official], i) => {
    const x = c1 + i * 2.05, y = 6.38, w = 1.9;
    s2.addShape(pres.shapes.ROUNDED_RECTANGLE, { x, y, w, h: 0.42, rectRadius: 0.06, fill: { color: C.background1 },
      line: { color: C.text2, width: 0.75, transparency: 70 }, objectName: "strip-" + i });
    if (official) {
      s2.addImage({ data: ic, x: x + 0.07, y: y + 0.06, w: 0.3, h: 0.3, objectName: "strip-" + i + "-icon", altText: t });
    } else {
      s2.addShape(pres.shapes.ROUNDED_RECTANGLE, { x: x + 0.07, y: y + 0.06, w: 0.3, h: 0.3, rectRadius: 0.03,
        fill: { color: CAT.terraform }, line: { type: "none" }, objectName: "strip-" + i + "-dot" });
      s2.addImage({ data: ic, x: x + 0.14, y: y + 0.13, w: 0.16, h: 0.16, objectName: "strip-" + i + "-icon",
        altText: t });
    }
    s2.addText(t, { x: x + 0.45, y, w: w - 0.5, h: 0.42, fontSize: 10, color: C.text1, margin: 0,
      valign: "middle", isTextBox: true, objectName: "strip-" + i + "-text" });
  });
  s2.addNotes("Solid arrows are calls in one chat turn, numbered 1-12 (see next slide). Cognito does two jobs: employees " +
    "sign in through the user pool and get temporary invoke-only AWS credentials from the identity pool (step 2), and the " +
    "harness gets a machine-to-machine token that the Gateway's CUSTOM_JWT authorizer verifies (steps 8-9). Dashed arrows " +
    "run in the background: KB ingestion, the Jira Lambda reading its token, and the Gateway verifying JWTs against Cognito.");

  // ======================= Slide 3: Request flow =======================
  const s3 = pres.addSlide({ masterName: "CONTENT", sectionTitle: "Architecture" });
  s3.addText("One chat turn, step by step", { placeholder: "title" });
  const steps = [
    ["Ask", "Employee opens the Streamlit UI.", CAT.external],
    ["Sign in", "Cognito user pool login; the identity pool swaps the ID token for temporary AWS credentials.", CAT.security],
    ["Call the backend", "UI invokes the Invoke Lambda with those credentials (invoke-only role).", CAT.compute],
    ["Start the agent", "Lambda calls invoke_harness; HARNESS_ARN is a Terraform-set env var.", CAT.compute],
    ["Load the skill", "Harness reads SKILL.md from s3://…/skills/.", CAT.storage],
    ["Search the KB", "search_knowledge_base (Gateway → KB Lambda) retrieves steps from s3://…/kb/.", CAT.ai],
    ["Reason", "Gemini (direct API, key from AgentCore Identity) plans the reply.", CAT.ai],
    ["Get a tool token", "Harness gets an M2M access token from Cognito (client credentials).", CAT.security],
    ["Call the tool", "Harness calls create_jira_ticket on the Gateway, which verifies the JWT.", CAT.ai],
    ["Invoke the Lambda", "Gateway invokes the Jira Tool Lambda using its own IAM role.", CAT.compute],
    ["Create the ticket", "Lambda reads its token from Secrets Manager and calls Jira.", CAT.security],
    ["Notify", "Lambda publishes to SNS; the issue key flows back to the UI.", CAT.integration],
  ];
  steps.forEach(([t, d, col], i) => {
    const colIdx = i < 6 ? 0 : 1, row = i % 6;
    const x = 0.5 + colIdx * 6.3, y = 1.3 + row * 0.92;
    s3.addShape(pres.shapes.OVAL, { x, y: y + 0.04, w: 0.55, h: 0.55, fill: { color: col }, line: { type: "none" },
      objectName: "flow-" + (i + 1) + "-dot" });
    s3.addText(String(i + 1), { x, y: y + 0.04, w: 0.55, h: 0.55, fontSize: 17, bold: true, color: C.background1,
      align: "center", valign: "middle", margin: 0, isTextBox: true, objectName: "flow-" + (i + 1) + "-num" });
    s3.addText(t, { x: x + 0.75, y, w: 5.25, h: 0.32, fontSize: 16, bold: true, color: C.text1, margin: 0,
      valign: "middle", isTextBox: true, objectName: "flow-" + (i + 1) + "-title" });
    s3.addText(d, { x: x + 0.75, y: y + 0.34, w: 5.25, h: 0.52, fontSize: 14, color: C.text2, margin: 0,
      valign: "top", isTextBox: true, objectName: "flow-" + (i + 1) + "-desc" });
  });
  s3.addNotes("Numbers match the badges on the runtime map. Steps 5 and 6 may happen in either order or repeat; " +
    "the harness decides. The M2M token in step 8 is cached by AgentCore Identity until it expires. If Jira fails, " +
    "the Lambda returns an error and the agent reports it without inventing a key.");

  // ======================= Slide 4: Terraform map =======================
  pres.addSection({ title: "Infrastructure as code" });
  const s4 = pres.addSlide({ masterName: "CONTENT", sectionTitle: "Infrastructure as code" });
  s4.addText("How Terraform builds it — no hardcoded values", { placeholder: "title" });

  function panel(s, x, y, w, h, title, id) {
    s.addShape(pres.shapes.ROUNDED_RECTANGLE, { x, y, w, h, rectRadius: 0.08, fill: { color: C.background2 },
      line: { type: "none" }, objectName: id });
    label(s, title, x + 0.2, y + 0.12, w - 0.4, { bold: true, color: C.text1, size: 13, h: 0.32, id: id + "-title" });
  }

  // source files panel
  panel(s4, 0.45, 1.35, 2.95, 5.5, "AI_Harness_Code/  (sources)", "src-panel");
  const src = [
    [A.doc, "KBDocs/*.pdf", "fileset() → s3 kb/"],
    [A.doc, "skills/SKILL.md", "fileset() → s3 skills/"],
    [A.doc, "System_Prompt.md", "file() → harness"],
    [A.json, "inline_schema.json", "jsondecode() → gateway"],
    [A.code, "Lambda code ×3", "archive_file → zip"],
    [A.param, "UI/ui_config.json", "local_file ← apply"],
  ];
  src.forEach(([ic, n, c], i) =>
    card(s4, { id: "src-" + i, x: 0.6, y: 1.9 + i * 0.82, w: 2.65, h: 0.72, aws: ic, name: n, cap: c,
      nameH: 0.34, capIndent: true }));

  // inputs / root / state
  const mx = 3.95, mw = 2.75;
  s4.addShape(pres.shapes.ROUNDED_RECTANGLE, { x: mx, y: 1.35, w: mw, h: 1.95, rectRadius: 0.08,
    fill: { color: C.background1 }, line: { color: C.text2, width: 0.75, transparency: 60 }, shadow: shadow(),
    objectName: "inputs-card" });
  label(s4, "Inputs", mx + 0.2, 1.45, mw - 0.4, { bold: true, color: C.text1, size: 13, h: 0.32, id: "inputs-title" });
  s4.addText([
    { text: "terraform.tfvars", options: { bold: true, color: C.text1 } },
    { text: " · names, Gemini, Jira", options: { breakLine: true } },
    { text: "data sources", options: { bold: true, color: C.text1 } },
    { text: " · account, region", options: { breakLine: true } },
    { text: "API keys", options: { bold: true, color: C.text1 } },
    { text: " · write-only, not in state", options: { breakLine: true } },
    { text: "backend.hcl", options: { bold: true, color: C.text1 } },
    { text: " · state bucket name" },
  ], { x: mx + 0.2, y: 1.82, w: mw - 0.3, h: 1.38, fontSize: 11, color: C.text2, margin: 0, valign: "top",
    paraSpaceAfter: 3, isTextBox: true, objectName: "inputs-text" });

  s4.addShape(pres.shapes.ROUNDED_RECTANGLE, { x: mx, y: 3.75, w: mw, h: 1.15, rectRadius: 0.08,
    fill: { color: C.background1 }, line: { color: CAT.terraform, width: 1.5 }, shadow: shadow(), objectName: "root-card" });
  s4.addShape(pres.shapes.ROUNDED_RECTANGLE, { x: mx + 0.15, y: 3.9, w: 0.5, h: 0.5, rectRadius: 0.05, fill: { color: CAT.terraform },
    line: { type: "none" }, objectName: "root-icon-bg" });
  s4.addImage({ data: I.tf, x: mx + 0.26, y: 4.01, w: 0.28, h: 0.28, objectName: "root-icon", altText: "Terraform" });
  s4.addText("infra/main.tf", { x: mx + 0.78, y: 3.85, w: mw - 0.88, h: 0.6, fontSize: 13, bold: true,
    color: C.text1, margin: 0, valign: "middle", isTextBox: true, objectName: "root-name" });
  label(s4, "wires modules · plan / apply", mx + 0.15, 4.5, mw - 0.3, { id: "root-cap" });

  s4.addShape(pres.shapes.ROUNDED_RECTANGLE, { x: mx, y: 5.35, w: mw, h: 1.5, rectRadius: 0.08,
    fill: { color: C.background1 }, line: { color: C.text2, width: 0.75, transparency: 60 }, shadow: shadow(),
    objectName: "state-card" });
  s4.addImage({ data: A.bucket, x: mx + 0.15, y: 5.48, w: 0.42, h: 0.42, objectName: "state-icon",
    altText: "S3 bucket icon" });
  s4.addText("Remote state", { x: mx + 0.7, y: 5.45, w: mw - 0.8, h: 0.45, fontSize: 13, bold: true, color: C.text1,
    margin: 0, valign: "middle", isTextBox: true, objectName: "state-name" });
  s4.addText("versioned = history · AES256\nplans saved per run · lockfile\nbucket auto-created by CI", { x: mx + 0.2, y: 5.95,
    w: mw - 0.3, h: 0.8, fontSize: 11, color: C.text2, margin: 0, valign: "top", isTextBox: true,
    objectName: "state-text" });

  arrow(s4, mx + mw / 2, 3.3, mx + mw / 2, 3.75, { id: "inputs-root" });
  arrow(s4, mx + mw / 2, 4.9, mx + mw / 2, 5.35, { both: true, id: "root-state" });
  arrow(s4, 3.4, 4.32, mx, 4.32, { id: "src-root" });
  arrow(s4, mx + mw, 4.32, 7.2, 4.32, { id: "root-modules" });

  // modules panel
  panel(s4, 7.2, 1.35, 5.68, 5.5, "modules/  →  AWS resources", "mod-panel");
  const mods = [
    ["storage", "S3 + objects, etag re-upload", A.s3],
    ["knowledge_base", "Bedrock KB · S3 Vectors", A.bedrock],
    ["lambda_function ×3", "Invoke · Jira · KB search", A.lambda],
    ["jira_secret", "Jira secret · write-only", A.secrets],
    ["cognito", "Cognito pools · clients · roles", A.cognito],
    ["gateway", "Gateway + 2 Lambda targets", A.agentcore],
    ["harness", "Harness · Gemini · Identity", A.agentcore],
    ["notifications", "SNS topic + email sub", A.sns],
    ["outputs.tf (root)", "ui_config.json · commands", A.param],
  ];
  mods.forEach(([n, c, ic], i) => {
    const x = 7.4 + (i % 2) * 2.7, y = 1.85 + Math.floor(i / 2) * 0.94;
    card(s4, { id: "mod-" + i, x, y, w: 2.55, h: 0.82, aws: ic, name: n, cap: c, nameH: 0.42 });
  });
  s4.addNotes("Source files are read straight from AI_Harness_Code with file(), fileset() and archive_file, so editing " +
    "SKILL.md or a KB PDF and running apply re-uploads it (etag = filemd5) ; then run terraform output kb_sync_command to re-index. " +
    "Account, region and partition come from data sources; the Jira token and Gemini key are write-only, so they never enter state.");

  await pres.writeFile({ fileName: OUT });
  await applyTheme(OUT, THEME);
  console.log("wrote", OUT);
})().catch((e) => { console.error(e); process.exit(1); });
