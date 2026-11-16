/* Targeted home autoplay checks, isolated profile, local fixture server only. */
const {chromium}=require(process.env.PLAYWRIGHT_MODULE||'playwright');
const fs=require('fs'),assert=require('assert/strict');
(async()=>{
 const browser=await chromium.launch({headless:true,executablePath:process.env.CHROME_EXECUTABLE});
 const page=await browser.newPage({viewport:{width:1280,height:1000}});
 const checks=[];const check=(name,value)=>{assert(value,name);checks.push(name)};
 const base=process.env.DEMO_URL||'http://127.0.0.1:8280/WebDemo/index.html?skipSplash=1';
 const out=process.env.DEMO_QA_OUT||'artifacts/webdemo-qa063-live';fs.mkdirSync(out,{recursive:true});
 try {
  await page.goto(base);await page.waitForFunction(()=>[...document.querySelectorAll('.life-cover video')].some(v=>!v.paused&&v.currentTime>0));
  const cover=page.locator('[data-id="sea-fishing"].life-cover video');
  check('portrait cover fills its existing 3:4 card',await cover.evaluate(v=>v.videoWidth===540&&v.videoHeight===960&&getComputedStyle(v).objectFit==='cover'));
  let resets=0,previous=0;for(let i=0;i<14;i++){await page.waitForTimeout(250);const t=await cover.evaluate(v=>v.currentTime);if(t<previous)resets++;previous=t;}
  check('home really wraps through the two-second loop',resets>0);
  await page.locator('#phone').screenshot({path:out+'/home-live-en.png'});
  const target=page.locator('[data-id="gardening"].life-cover');await target.scrollIntoViewIfNeeded();
  await page.waitForFunction(()=>{const v=document.querySelector('[data-id="gardening"].life-cover video');return v&&!v.paused&&v.currentTime>0});
  check('offscreen sea cover pauses',await cover.evaluate(v=>v.paused));
  check('at most one cover plays after scrolling',await page.locator('.life-cover video').evaluateAll(vs=>vs.filter(v=>!v.paused).length===1));
  await page.locator('[data-action="calendar"]').click();await page.waitForTimeout(400);
  check('calendar freezes every home loop',await page.locator('.life-cover video').evaluateAll(vs=>vs.every(v=>v.paused)));
  await page.keyboard.press('Escape');await page.waitForTimeout(400);
  await page.emulateMedia({reducedMotion:'reduce'});await page.waitForTimeout(200);
  check('Reduce Motion stops home without a reload',await page.locator('.life-cover video').evaluateAll(vs=>vs.every(v=>v.paused)));
  await page.emulateMedia({reducedMotion:'no-preference'});await target.click();await page.waitForTimeout(400);
  const pack=JSON.parse(fs.readFileSync('DiaryOneProductUI/Resources/NexleapDemoMedia1029.bundle/chapter-manifest.json'));
  check('detail keeps full garden narrative',await page.locator('.intro .summary').textContent()===pack.chapters.find(c=>c.id==='gardening').summary.en);
  await page.locator('.detail-nav [data-action="back"]').click();await page.selectOption('#language-lab','zh-CN');await page.selectOption('#theme-lab','dark');await page.waitForTimeout(500);
  check('home uses half-length Chinese paragraphs',await page.locator('.event-summary').evaluateAll(ns=>ns.every(n=>n.textContent.length>=27&&n.textContent.length<=36)));
  check('all teasers preserve a paragraph at about half original length',pack.chapters.every(c=>{const ratio=c.teaser.en.split(/\s+/).length/c.summary.en.split(/\s+/).length;return ratio>=.4&&ratio<=.6}));
  await page.locator('#screen').evaluate(n=>n.scrollTop=0);await page.waitForTimeout(300);
  await page.locator('#phone').screenshot({path:out+'/home-live-zh-dark.png'});
  const fallback=await browser.newPage();await fallback.route('**/hero.mp4',r=>r.abort());await fallback.goto(base);
  await fallback.waitForFunction(()=>document.querySelector('[data-id="sea-fishing"].life-cover>img'));
  check('failed preview leaves a clickable poster',await fallback.locator('[data-id="sea-fishing"].life-cover>img').evaluate(i=>i.complete&&i.naturalWidth>0));
  check('failed preview adds no nested retry control',await fallback.locator('.life-cover button').count()===0);
  await fallback.locator('[data-id="sea-fishing"].life-cover').click();await fallback.locator('.detail-nav').waitFor();
  check('failed preview does not block detail navigation',await fallback.locator('.intro h2').textContent()==='A tug from the blue');
  fs.writeFileSync(process.env.DEMO_QA_RECEIPT||'docs/evidence-1029/HOME063_LIVE_ACCEPTANCE.json',JSON.stringify({status:'PASS',checks,manifest:await page.evaluate(()=>window.NEXLEAP_DEMO.manifestSHA256)},null,2));
  console.log('PASS '+checks.length+' home checks');
 } finally {await browser.close()}
})().catch(e=>{console.error(e);process.exitCode=1});
