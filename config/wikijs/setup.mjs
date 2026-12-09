// First-run setup for the Wiki (service wikijs-setup). Safe to re-run.
//  1. finishes Wiki.js's installation, so its setup form is never shown
//     (local admin: ADMIN_EMAIL + WIKIJS_ADMIN_PASSWORD, at /login?all=1)
//  2. adds the suite's sign-in ("maktab"); new people join the "Maktab team" group,
//     which can read and write; the suite admin's sign-in is a Wiki administrator
//  3. makes the Wiki private (visitors who are not signed in see nothing)
//  4. Arabic, the suite's name, logo and colours
const env = (k, d) => process.env[k] || d;
const WIKI = env("WIKI_URL", "http://wikijs:3000");
const DOMAIN = env("MAKTAB_DOMAIN");
const NAME = env("SUITE_NAME", "Maktab Suite");
const EMAIL = env("ADMIN_EMAIL").toLowerCase();
const PASSWORD = env("WIKIJS_ADMIN_PASSWORD");
const AUTH = `https://auth.${DOMAIN}/application/o`;
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const log = (m) => console.log(m);

async function page() {
  try {
    const r = await fetch(`${WIKI}/`, { redirect: "manual" });
    return r.status < 500 ? await r.text() : null;
  } catch {
    return null;
  }
}
async function waitFor(test, what, tries = 90) {
  for (let i = 0; i < tries; i++) {
    const html = await page();
    if (html !== null && test(html)) return;
    await sleep(10000);
  }
  throw new Error(`timed out waiting for ${what}`);
}
let token = "";
async function gql(query, variables = {}) {
  const r = await fetch(`${WIKI}/graphql`, {
    method: "POST",
    headers: {
      "content-type": "application/json",
      ...(token && { authorization: `Bearer ${token}` }),
    },
    body: JSON.stringify({ query, variables }),
  });
  const j = await r.json();
  if (j.errors) throw new Error(j.errors.map((e) => e.message).join("; "));
  return j.data;
}
const ok = (res, what) => {
  if (res && res.responseResult && !res.responseResult.succeeded)
    throw new Error(`${what}: ${res.responseResult.message}`);
  return res;
};

if (!DOMAIN || !EMAIL || !PASSWORD)
  throw new Error(
    "MAKTAB_DOMAIN, ADMIN_EMAIL and WIKIJS_ADMIN_PASSWORD are required",
  );

// 1. installation
await waitFor(() => true, "the Wiki to start");
if ((await page()).includes("<setup")) {
  const r = await fetch(`${WIKI}/finalize`, {
    method: "POST",
    headers: { "content-type": "application/json" },
    body: JSON.stringify({
      adminEmail: EMAIL,
      adminPassword: PASSWORD,
      adminPasswordConfirm: PASSWORD,
      siteUrl: `https://wiki.${DOMAIN}`,
      telemetry: false,
    }),
  });
  const j = await r.json();
  if (!j.ok) throw new Error(`installation failed: ${j.error || r.status}`);
  log("ok   Wiki installed");
  await sleep(5000);
}
await waitFor(
  (h) => !h.includes("<setup"),
  "the Wiki to restart after installation",
);
for (let i = 0; i < 30 && !token; i++) {
  try {
    const d = await gql(
      `mutation($u:String!,$p:String!){authentication{login(username:$u,password:$p,strategy:"local"){responseResult{succeeded message} jwt}}}`,
      { u: EMAIL, p: PASSWORD },
    );
    if (!d.authentication.login.responseResult.succeeded) {
      log(
        "skip the local Wiki admin password was changed; leaving the settings as they are",
      );
      process.exit(0);
    }
    token = d.authentication.login.jwt;
  } catch {
    await sleep(10000);
  }
}
if (!token) throw new Error("could not sign in to the Wiki");

// 2. groups and the suite's sign-in
const groups = (await gql(`{groups{list{id name}}}`)).groups.list;
const TEAM = "فريق مكتب · Maktab team";
let team = groups.find((g) => g.name === TEAM);
if (!team) {
  const d = await gql(
    `mutation($n:String!){groups{create(name:$n){responseResult{succeeded message} group{id}}}}`,
    { n: TEAM },
  );
  team = ok(d.groups.create, "create group").group;
  const roles = [
    "read:pages",
    "read:assets",
    "read:comments",
    "write:pages",
    "manage:pages",
    "delete:pages",
    "write:assets",
    "manage:assets",
    "write:comments",
    "read:source",
    "read:history",
  ];
  ok(
    (
      await gql(
        `mutation($id:Int!,$n:String!,$p:[String]!,$r:[PageRuleInput]!){groups{update(id:$id,name:$n,redirectOnLogin:"/",permissions:$p,pageRules:$r){responseResult{succeeded message}}}}`,
        {
          id: team.id,
          n: TEAM,
          p: roles,
          r: [
            {
              id: "maktab",
              deny: false,
              match: "START",
              roles,
              path: "",
              locales: [],
            },
          ],
        },
      )
    ).groups.update,
    "set group permissions",
  );
  log("ok   group created: " + TEAM);
}

const active = (
  await gql(
    `{authentication{activeStrategies{key strategy{key} displayName order isEnabled config{key value} selfRegistration domainWhitelist autoEnrollGroups}}}`,
  )
).authentication.activeStrategies;
const keep = active
  .filter((s) => s.key !== "maktab")
  .map((s) => ({
    key: s.key,
    strategyKey: s.strategy.key,
    displayName: s.displayName,
    order: s.order + 1,
    isEnabled: s.isEnabled,
    config: s.config.map((c) => ({
      key: c.key,
      value: JSON.stringify({ v: JSON.parse(c.value).value }),
    })),
    selfRegistration: s.selfRegistration,
    domainWhitelist: s.domainWhitelist,
    autoEnrollGroups: s.autoEnrollGroups,
  }));
const oidc = {
  clientId: "wiki",
  clientSecret: env("WIKI_OIDC_CLIENT_SECRET", ""),
  authorizationURL: `${AUTH}/authorize/`,
  tokenURL: `${AUTH}/token/`,
  userInfoURL: `${AUTH}/userinfo/`,
  skipUserProfile: false,
  issuer: `${AUTH}/wiki/`,
  emailClaim: "email",
  displayNameClaim: "name",
  pictureClaim: "picture",
  mapGroups: false,
  groupsClaim: "groups",
  logoutURL: `${AUTH}/wiki/end-session/`,
  acrValues: "",
};
const maktab = {
  key: "maktab",
  strategyKey: "oidc",
  displayName: NAME,
  order: 0,
  isEnabled: true,
  config: Object.entries(oidc).map(([key, v]) => ({
    key,
    value: JSON.stringify({ v }),
  })),
  selfRegistration: true,
  domainWhitelist: [],
  autoEnrollGroups: [team.id],
};
ok(
  (
    await gql(
      `mutation($s:[AuthenticationStrategyInput]!){authentication{updateStrategies(strategies:$s){responseResult{succeeded message}}}}`,
      { s: [maktab, ...keep] },
    )
  ).authentication.updateStrategies,
  "save sign-in",
);
log("ok   suite sign-in configured");

// the suite admin, signing in through the suite, is a Wiki administrator
const users = (await gql(`{users{list{id email providerKey}}}`)).users.list;
if (!users.some((u) => u.providerKey === "maktab" && u.email === EMAIL)) {
  ok(
    (
      await gql(
        `mutation($e:String!){users{create(email:$e,name:"مدير مكتب",providerKey:"maktab",groups:[1],mustChangePassword:false,sendWelcomeEmail:false){responseResult{succeeded message}}}}`,
        { e: EMAIL },
      )
    ).users.create,
    "create admin",
  );
  log("ok   suite admin linked");
}

// 3. private: visitors who are not signed in get no access (group 2 = Guests)
ok(
  (
    await gql(
      `mutation{groups{update(id:2,name:"Guests",redirectOnLogin:"/",permissions:[],pageRules:[]){responseResult{succeeded message}}}}`,
    )
  ).groups.update,
  "make private",
);
log("ok   Wiki is private to suite members");

// 4. look and language (best effort: the language pack is downloaded from the Wiki.js site)
const best = async (what, fn) => {
  try {
    await fn();
    log("ok   " + what);
  } catch (e) {
    log(`warn ${what}: ${e.message}`);
  }
};
await best("name, logo and one-click sign-in", async () =>
  ok(
    (
      await gql(
        `mutation($t:String!,$h:String!,$l:String!,$b:String!){site{updateConfig(title:$t,host:$h,logoUrl:$l,authAutoLogin:true,authLoginBgUrl:$b){responseResult{succeeded message}}}}`,
        {
          t: `${NAME} · Wiki`,
          h: `https://wiki.${DOMAIN}`,
          l: `https://${DOMAIN}/_maktab/mark.svg`,
          b: `https://${DOMAIN}/_maktab/bg.svg`,
        },
      )
    ).site.updateConfig,
    "site",
  ),
);
await best("colours", async () =>
  ok(
    (
      await gql(
        `mutation($c:String!){theming{setConfig(theme:"default",iconset:"mdi",darkMode:false,injectCSS:$c,injectHead:"",injectBody:""){responseResult{succeeded message}}}}`,
        {
          c: ".v-application .nav-header{background-color:#0b5d3b!important;border-bottom:2px solid #d6a84a}.v-application .primary{background-color:#0b5d3b!important;border-color:#0b5d3b!important}.v-application .primary--text{color:#0b5d3b!important;caret-color:#0b5d3b!important}",
        },
      )
    ).theming.setConfig,
    "theme",
  ),
);
await best("Arabic", async () => {
  ok(
    (
      await gql(
        `mutation{localization{downloadLocale(locale:"ar"){responseResult{succeeded message}}}}`,
      )
    ).localization.downloadLocale,
    "download",
  );
  ok(
    (
      await gql(
        `mutation{localization{updateLocale(locale:"ar",autoUpdate:true,namespacing:false,namespaces:[]){responseResult{succeeded message}}}}`,
      )
    ).localization.updateLocale,
    "set",
  );
});
log("Wiki ready: https://wiki." + DOMAIN);
