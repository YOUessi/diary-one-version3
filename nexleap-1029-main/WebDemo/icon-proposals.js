/* UI-DEV-038: B / spatial adopted by the user as the product default.
 * 24 × 24 grid; 1.65 pt resting / 1.9 pt selected; round caps and joins.
 * Account is deliberately sourced unchanged from the approved Figma assets.
 * A and C remain comparison-only; Account geometry remains unchanged.
 */
(() => {
  const sets={
    editorial:{name:'A · 轻量索引',description:'以时间条、叠片、连接端点为线索，低装饰，沿用阅读界面的秩序感。',
      diary:'<path d="M5 4v16M10 5h9M10 12h6M10 19h8"/>',
      memory:'<rect x="7" y="7" width="13" height="13" rx="3"/><path d="M15 4H7a3 3 0 0 0-3 3v8"/>',
      device:'<rect x="3.5" y="6" width="17" height="12" rx="4"/><circle cx="12" cy="12" r="1.6" fill="currentColor" stroke="none"/>'},
    spatial:{name:'B · 留白网格',description:'以格子、层叠、链环组织信息。更具结构感；链环强调连接，而不是耳机外形。',
      diary:'<rect x="4" y="4" width="6" height="6" rx="2"/><rect x="14" y="4" width="6" height="6" rx="2"/><rect x="4" y="14" width="6" height="6" rx="2"/><rect x="14" y="14" width="6" height="6" rx="2"/>',
      memory:'<rect x="5" y="4" width="14" height="12" rx="3"/><path d="M8 20h8a3 3 0 0 0 3-3"/>',
      device:'<path d="m9.5 14.5 5-5M8.5 15.5l-1 1a3.2 3.2 0 0 0 4.5 4.5l4-4a3.2 3.2 0 0 0 0-4.5M15.5 8.5l1-1a3.2 3.2 0 0 0-4.5-4.5l-4 4a3.2 3.2 0 0 0 0 4.5"/>'},
    rhythm:{name:'C · 柔和节奏',description:'以起伏、留存、近场信号表达生活、记忆和设备。线条最柔和，但识别更依赖文字。',
      diary:'<path d="M4 7c3-3 5 3 8 0s5 3 8 0M4 12c3-3 5 3 8 0s5 3 8 0M4 17c3-3 5 3 8 0s5 3 8 0"/>',
      memory:'<rect x="5" y="4" width="14" height="16" rx="4"/><path d="M9 8h6M9 12h4"/>',
      device:'<circle cx="12" cy="12" r="2"/><path d="M6.5 6.5a7.8 7.8 0 0 0 0 11M17.5 6.5a7.8 7.8 0 0 1 0 11"/>'}
  };
  function svg(family,name,selected=false){const path=sets[family]?.[name];return path?'<span class="icon" aria-hidden="true"><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="'+(selected?1.9:1.65)+'" stroke-linecap="round" stroke-linejoin="round">'+path+'</svg></span>':'';}
  window.NEXLEAP_ICON_PROPOSALS={adopted:'spatial',sets,svg};
})();
