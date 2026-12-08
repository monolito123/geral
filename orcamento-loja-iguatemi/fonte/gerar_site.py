# -*- coding: utf-8 -*-
"""Gera index.html (site de apresentação) a partir de dados.py."""
import sys, os, html
sys.path.insert(0, os.path.dirname(__file__))
import dados as D

OUT = os.path.join(os.path.dirname(__file__), "..", "index.html")
e = html.escape


def brl(v):
    s = f"{v:,.2f}".replace(",", "X").replace(".", ",").replace("X", ".")
    return f"R$ {s}"


# Ícones (traço simples, herdam a cor do texto)
ICONS = {
    "printer": '<path d="M18 22V10h28v12"/><rect x="8" y="22" width="48" height="22" rx="4"/><path d="M18 36h28v18H18z"/><path d="M24 42h16M24 48h12"/><circle cx="48" cy="29" r="1.6" fill="currentColor"/>',
    "label": '<rect x="10" y="14" width="44" height="30" rx="4"/><path d="M20 44v8h24v-8"/><path d="M18 22h4M24 22h2M28 22h4M34 22h2M38 22h6"/><path d="M18 30h28"/>',
    "laptop": '<rect x="14" y="14" width="36" height="24" rx="2"/><path d="M8 46h48l-4-8H12z"/>',
    "tag": '<path d="M12 12h20l20 20-20 20-20-20z" transform="rotate(0)"/><circle cx="22" cy="22" r="3.5"/><path d="M22 22c-8-6-12 2-16-4"/><path d="M30 34h10M30 40h6"/>',
    "tissue": '<path d="M12 46l10-30h26l-6 30z"/><path d="M22 16c4 6 10 8 26 0"/><path d="M18 30h24M15 38h24"/>',
    "roll": '<ellipse cx="18" cy="32" rx="8" ry="16"/><path d="M18 16h30c4 0 8 7 8 16s-4 16-8 16H18"/><ellipse cx="18" cy="32" rx="3" ry="6"/><path d="M40 48v8"/>',
    "pin": '<circle cx="20" cy="18" r="6"/><path d="M24 22l26 26"/><circle cx="40" cy="14" r="5"/><path d="M37 18l-14 34"/>',
    "hanger": '<path d="M32 22c0-6 8-6 8-11s-4-6-8-6-7 2-7 5"/><path d="M32 22L6 42c-2 2 0 5 3 5h46c3 0 5-3 3-5z"/>',
    "mannequin": '<circle cx="32" cy="10" r="5"/><path d="M24 18h16l2 10-4 6 2 14H24l2-14-4-6z"/><path d="M32 48v8M22 58h20"/>',
    "chair": '<path d="M20 8h24v24H20z"/><path d="M16 34h32v6H16z"/><path d="M20 40l-4 18M44 40l4 18M24 40v12M40 40v12"/>',
    "rug": '<rect x="8" y="16" width="48" height="32" rx="2"/><rect x="14" y="22" width="36" height="20"/><path d="M8 20H4M8 28H4M8 36H4M8 44H4M56 20h4M56 28h4M56 36h4M56 44h4"/>',
    "sideboard": '<rect x="6" y="18" width="52" height="24" rx="2"/><path d="M32 18v24M26 30h-2M40 30h-2"/><path d="M12 42l-2 14M52 42l2 14"/>',
    "flower": '<path d="M32 56V30"/><path d="M22 56h20l-3-12H25z"/><circle cx="32" cy="16" r="5"/><circle cx="23" cy="22" r="5"/><circle cx="41" cy="22" r="5"/><path d="M32 40c-6-2-10-8-10-14M32 36c6-2 9-6 10-12"/>',
}


def icon_svg(name, size=64):
    return (f'<svg viewBox="0 0 64 64" width="{size}" height="{size}" fill="none" stroke="currentColor" '
            f'stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">{ICONS[name]}</svg>')


total = sum(i["preco"] * i["qtd"] for i in D.ITENS)
n_alta = sum(1 for i in D.ITENS if i["confianca"] == "alta")
n_verif = sum(1 for i in D.ITENS if D.ESTOQUE[i["slug"]] == "ok")
maior = max(D.ITENS, key=lambda i: i["preco"] * i["qtd"])

# ---------- tabela resumo
rows = []
for it in D.ITENS:
    sub = it["preco"] * it["qtd"]
    rows.append(f"""
      <tr>
        <td class="num">{it['n']}</td>
        <td><a href="#{it['slug']}" class="rowlink">{e(it['produto'])}</a><div class="muted">{e(it['marca'])}</div></td>
        <td>{e(it['loja'])}</td>
        <td class="c">{it['qtd']} <span class="muted">{e(it['unidade'])}</span></td>
        <td class="r">{brl(it['preco'])}</td>
        <td class="r strong">{brl(sub)}</td>
        <td class="c"><span class="badge c-{it['confianca']}">{D.CONF_TXT[it['confianca']]}</span></td>
        <td class="c"><a class="ext" href="{e(it['link'])}" target="_blank" rel="noopener">Comprar ↗</a></td>
      </tr>""")

# ---------- cards
cards = []
for it in D.ITENS:
    sub = it["preco"] * it["qtd"]
    if it["img"]:
        media = f'<img src="{e(it["img"])}" alt="{e(it["marca"])}" loading="lazy">'
        fc = D.FOTOS.get(it["slug"])
        if fc is None:
            cred = '<span class="credit">foto do anúncio</span>'
        elif fc[1]:
            cred = f'<a class="credit" href="{e(fc[1])}" target="_blank" rel="noopener">{e(fc[0])}</a>'
        else:
            cred = f'<span class="credit">{e(fc[0])}</span>'
    else:
        media = f'<div class="illus">{icon_svg(it["icon"], 92)}</div>'
        cred = '<span class="credit">ilustração · fotos no anúncio</span>'
    pstat = ('<span class="pill ok">em estoque · conferido 08/12</span>' if D.ESTOQUE[it["slug"]] == "ok"
             else '<span class="pill warn">estoque não conferível · ver link</span>')
    cards.append(f"""
    <article class="card" id="{it['slug']}">
      <div class="media">{media}<span class="idx">{it['n']:02d}</span>{cred}</div>
      <div class="body">
        <p class="kicker">{e(it['produto'])}</p>
        <h3>{e(it['marca'])}</h3>
        <p class="spec">{e(it['espec'])}</p>
        <div class="price">
          <div><span class="big">{brl(sub)}</span><span class="muted"> · {it['qtd']} × {brl(it['preco'])} ({e(it['unidade'])})</span></div>
          {pstat}
        </div>
        <div class="deliv c-{it['confianca']}">
          <strong>Chance de chegar até 15/12: {D.CONF_TXT[it['confianca']]}</strong>
          <span>{e(it['prazo'])}</span>
        </div>
        <p class="obs">{e(it['obs'])}</p>
        <div class="actions">
          <a class="btn primary" href="{e(it['link'])}" target="_blank" rel="noopener">Comprar em {e(it['loja'].split(' (')[0])} ↗</a>
        </div>
        <details class="planb">
          <summary>Plano B <span class="muted">· {e(it['planob']['preco'])}</span></summary>
          <p>{e(it['planob']['txt'])}</p>
          <a href="{e(it['planob']['link'])}" target="_blank" rel="noopener">Abrir Plano B ↗</a>
        </details>
      </div>
    </article>""")

# ---------- links indexados
links = []
for it in D.ITENS:
    links.append(f"""<li><span class="lref">{it['n']}a</span><span class="lname">{e(it['produto'])} — compra</span>
      <a href="{e(it['link'])}" target="_blank" rel="noopener">{e(it['link'])}</a></li>""")
    links.append(f"""<li><span class="lref">{it['n']}b</span><span class="lname">{e(it['produto'])} — Plano B</span>
      <a href="{e(it['planob']['link'])}" target="_blank" rel="noopener">{e(it['planob']['link'])}</a></li>""")
for k, (nome, url) in enumerate(D.REFERENCIAS, 1):
    links.append(f"""<li><span class="lref">R{k}</span><span class="lname">{e(nome)}</span>
      <a href="{e(url)}" target="_blank" rel="noopener">{e(url)}</a></li>""")

# barras de composição do custo
bars = []
for it in sorted(D.ITENS, key=lambda i: -i["preco"] * i["qtd"]):
    sub = it["preco"] * it["qtd"]
    pct = sub / total * 100
    bars.append(f"""<div class="bar"><span class="bl">{e(it['produto'])}</span>
      <span class="bt"><span class="bf" style="width:{pct:.1f}%"></span></span>
      <span class="bv">{brl(sub)} <span class="muted">({pct:.0f}%)</span></span></div>""")

page = f"""<!DOCTYPE html>
<html lang="pt-BR">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Orçamento — Loja Iguatemi Brasília</title>
<meta name="description" content="Orçamento custo-benefício dos 13 itens da loja, com links de compra e foco em entrega até 15/12.">
<meta name="robots" content="noindex">
<style>
:root {{
  --ink:#1d1f22; --ink2:#4a4f57; --muted:#7a8089; --line:#e3e5e8; --bg:#f6f7f8; --card:#fff;
  --silver1:#f4f5f7; --silver2:#d9dce1; --silver3:#a9aeb6; --accent:#2f3542;
  --ok:#2e7d4f; --okbg:#e6f4ea; --mid:#8a6100; --midbg:#fff4d6; --low:#a3322a; --lowbg:#fde7e4;
}}
* {{ box-sizing:border-box; }}
html {{ scroll-behavior:smooth; }}
body {{ margin:0; font:15px/1.55 -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, "Helvetica Neue", Arial, sans-serif; color:var(--ink); background:var(--bg); }}
a {{ color:#24508f; }}
.wrap {{ max-width:1180px; margin:0 auto; padding:0 20px; }}
header.hero {{ background:linear-gradient(135deg,#fafbfc 0%,#e4e7eb 45%,#c9cdd3 100%); border-bottom:1px solid var(--silver2); }}
.hero .wrap {{ padding-top:44px; padding-bottom:36px; }}
.eyebrow {{ letter-spacing:.18em; text-transform:uppercase; font-size:12px; color:var(--ink2); margin:0 0 8px; }}
h1 {{ font-size:clamp(28px,4.4vw,46px); line-height:1.08; margin:0 0 10px; font-weight:700; letter-spacing:-.02em; }}
.lede {{ max-width:760px; color:var(--ink2); margin:0 0 26px; font-size:16px; }}
.kpis {{ display:grid; grid-template-columns:repeat(4,minmax(0,1fr)); gap:12px; }}
.kpi {{ background:rgba(255,255,255,.72); border:1px solid rgba(255,255,255,.9); border-radius:14px; padding:14px 16px; backdrop-filter:blur(4px); }}
.kpi .l {{ font-size:12px; color:var(--ink2); text-transform:uppercase; letter-spacing:.06em; }}
.kpi .v {{ font-size:26px; font-weight:700; font-variant-numeric:tabular-nums; margin-top:2px; }}
.kpi .s {{ font-size:12px; color:var(--muted); }}
nav.top {{ position:sticky; top:0; z-index:10; background:rgba(255,255,255,.92); backdrop-filter:blur(6px); border-bottom:1px solid var(--line); }}
nav.top .wrap {{ display:flex; gap:18px; align-items:center; height:48px; overflow-x:auto; white-space:nowrap; }}
nav.top a {{ text-decoration:none; color:var(--ink2); font-size:14px; }}
nav.top a:hover {{ color:var(--ink); }}
nav.top .dl {{ margin-left:auto; background:var(--accent); color:#fff; padding:6px 12px; border-radius:8px; }}
section {{ padding:38px 0 8px; }}
h2 {{ font-size:22px; margin:0 0 6px; letter-spacing:-.01em; }}
.sub {{ color:var(--muted); margin:0 0 18px; }}
.alert {{ background:#fff; border:1px solid var(--line); border-left:4px solid var(--accent); border-radius:10px; padding:14px 16px; margin:0 0 8px; color:var(--ink2); }}
.alert strong {{ color:var(--ink); }}
.tablewrap {{ overflow-x:auto; background:#fff; border:1px solid var(--line); border-radius:14px; }}
table {{ width:100%; border-collapse:collapse; min-width:860px; }}
th, td {{ padding:11px 12px; border-bottom:1px solid var(--line); vertical-align:top; text-align:left; font-size:14px; }}
th {{ background:var(--silver1); font-size:12px; text-transform:uppercase; letter-spacing:.05em; color:var(--ink2); position:sticky; top:0; }}
td.r, th.r {{ text-align:right; font-variant-numeric:tabular-nums; white-space:nowrap; }}
td.c, th.c {{ text-align:center; white-space:nowrap; }}
td.num {{ color:var(--muted); font-variant-numeric:tabular-nums; }}
.strong {{ font-weight:700; }}
.muted {{ color:var(--muted); font-size:.92em; }}
.rowlink {{ color:var(--ink); font-weight:600; text-decoration:none; }}
.rowlink:hover {{ text-decoration:underline; }}
tfoot td {{ background:var(--accent); color:#fff; font-weight:700; font-size:16px; border:none; }}
.badge {{ display:inline-block; padding:2px 10px; border-radius:999px; font-size:12px; font-weight:700; }}
.badge.c-alta {{ background:var(--okbg); color:var(--ok); }}
.badge.c-media {{ background:var(--midbg); color:var(--mid); }}
.badge.c-baixa {{ background:var(--lowbg); color:var(--low); }}
.ext {{ white-space:nowrap; }}
.grid {{ display:grid; grid-template-columns:repeat(auto-fill,minmax(340px,1fr)); gap:18px; }}
.card {{ background:var(--card); border:1px solid var(--line); border-radius:16px; overflow:hidden; display:flex; flex-direction:column; scroll-margin-top:64px; }}
.card:target {{ outline:3px solid var(--silver3); }}
.media {{ position:relative; aspect-ratio:16/10; background:radial-gradient(120% 120% at 30% 20%,#ffffff 0%,#eceef1 45%,#cfd3d9 100%); display:flex; align-items:center; justify-content:center; }}
.media {{ overflow:hidden; }} .media img {{ position:absolute; inset:0; width:100%; height:100%; object-fit:contain; background:#fff; padding:12px; }}
.illus {{ color:#5d636d; filter:drop-shadow(0 2px 0 rgba(255,255,255,.8)); }}
.idx {{ position:absolute; left:12px; top:10px; font-weight:700; font-size:13px; color:var(--ink2); background:rgba(255,255,255,.85); padding:2px 8px; border-radius:8px; }}
.credit {{ position:absolute; right:10px; bottom:8px; max-width:calc(100% - 20px); font-size:10.5px; line-height:1.3; text-align:right; color:var(--muted); background:rgba(255,255,255,.88); padding:2px 6px; border-radius:6px; text-decoration:none; }} a.credit:hover {{ text-decoration:underline; }}
.body {{ padding:16px 18px 18px; display:flex; flex-direction:column; gap:10px; flex:1; }}
.kicker {{ margin:0; font-size:12px; letter-spacing:.08em; text-transform:uppercase; color:var(--muted); }}
.card h3 {{ margin:0; font-size:18px; line-height:1.25; }}
.spec {{ margin:0; color:var(--ink2); font-size:14px; }}
.price {{ display:flex; flex-wrap:wrap; gap:6px 10px; align-items:center; justify-content:space-between; border-top:1px dashed var(--line); padding-top:10px; }}
.big {{ font-size:22px; font-weight:700; font-variant-numeric:tabular-nums; }}
.pill {{ font-size:11px; padding:2px 8px; border-radius:999px; font-weight:600; }}
.pill.ok {{ background:var(--okbg); color:var(--ok); }}
.pill.warn {{ background:#eef0f3; color:var(--ink2); }}
.deliv {{ border-radius:10px; padding:10px 12px; font-size:13px; display:flex; flex-direction:column; gap:2px; }}
.deliv.c-alta {{ background:var(--okbg); }} .deliv.c-alta strong {{ color:var(--ok); }}
.deliv.c-media {{ background:var(--midbg); }} .deliv.c-media strong {{ color:var(--mid); }}
.deliv.c-baixa {{ background:var(--lowbg); }} .deliv.c-baixa strong {{ color:var(--low); }}
.obs {{ margin:0; font-size:13px; color:var(--ink2); }}
.actions {{ margin-top:auto; }}
.btn {{ display:inline-block; text-decoration:none; border-radius:10px; padding:10px 14px; font-weight:600; font-size:14px; }}
.btn.primary {{ background:var(--accent); color:#fff; }}
.btn.primary:hover {{ background:#000; }}
.planb {{ border:1px solid var(--line); border-radius:10px; padding:8px 12px; font-size:13px; }}
.planb summary {{ cursor:pointer; font-weight:600; }}
.planb p {{ margin:8px 0 6px; color:var(--ink2); }}
.bars {{ background:#fff; border:1px solid var(--line); border-radius:14px; padding:16px; display:flex; flex-direction:column; gap:8px; }}
.bar {{ display:grid; grid-template-columns:220px 1fr 170px; gap:12px; align-items:center; font-size:14px; }}
.bt {{ height:12px; background:var(--silver1); border-radius:6px; overflow:hidden; }}
.bf {{ display:block; height:100%; background:linear-gradient(90deg,#8d939c,#3d434c); border-radius:6px; }}
.bv {{ text-align:right; font-variant-numeric:tabular-nums; }}
.timeline {{ list-style:none; padding:0; margin:0; display:grid; gap:10px; }}
.timeline li {{ background:#fff; border:1px solid var(--line); border-radius:12px; padding:12px 16px; display:grid; grid-template-columns:150px 1fr; gap:12px; }}
.timeline .when {{ font-weight:700; }}
ol.links {{ list-style:none; padding:0; margin:0; background:#fff; border:1px solid var(--line); border-radius:14px; }}
ol.links li {{ display:grid; grid-template-columns:48px 260px 1fr; gap:10px; padding:9px 14px; border-bottom:1px solid var(--line); font-size:13px; align-items:baseline; }}
ol.links li:last-child {{ border-bottom:none; }}
.lref {{ font-weight:700; color:var(--muted); font-variant-numeric:tabular-nums; }}
ol.links a {{ word-break:break-all; }}
footer {{ padding:36px 0 50px; color:var(--muted); font-size:13px; }}
@media (max-width:820px) {{
  .kpis {{ grid-template-columns:repeat(2,minmax(0,1fr)); }} .kpi .v {{ font-size:19px; white-space:nowrap; }}
  .bar {{ grid-template-columns:1fr; gap:4px; }} .bv {{ text-align:left; }}
  ol.links li {{ grid-template-columns:40px 1fr; }} ol.links li a {{ grid-column:1 / -1; }}
  .timeline li {{ grid-template-columns:1fr; gap:2px; }}
}}
@media print {{
  nav.top, .actions, details.planb {{ display:none !important; }}
  body {{ background:#fff; }} .card {{ break-inside:avoid; }} section {{ padding-top:16px; }}
}}
</style>
</head>
<body>
<header class="hero">
  <div class="wrap">
    <p class="eyebrow">Orçamento · Loja de roupas femininas · Iguatemi Brasília</p>
    <h1>13 itens para abrir a loja,<br>com entrega até 15/12</h1>
    <p class="lede">Uma escolha de melhor custo-benefício por item, com link direto de compra, chance de chegar até 15/12 e um Plano B quando o prazo não for garantido. Pesquisa de {D.DATA_PESQUISA}.</p>
    <div class="kpis">
      <div class="kpi"><div class="l">Investimento total</div><div class="v">{brl(total)}</div><div class="s">13 itens, quantidades de abertura</div></div>
      <div class="kpi"><div class="l">Prazo-alvo</div><div class="v">15/12</div><div class="s">pedir tudo até 09/12</div></div>
      <div class="kpi"><div class="l">Chance alta de chegar</div><div class="v">{n_alta} de 13</div><div class="s">loja em Brasília ou FULL; os demais têm Plano B</div></div>
      <div class="kpi"><div class="l">Maior gasto</div><div class="v">{e(maior['produto'])}</div><div class="s">{brl(maior['preco']*maior['qtd'])}</div></div>
    </div>
  </div>
</header>

<nav class="top"><div class="wrap">
  <a href="#resumo">Resumo</a><a href="#itens">Itens</a><a href="#custos">Composição</a><a href="#cronograma">Cronograma</a><a href="#links">Links indexados</a><a href="#premissas">Premissas</a>
  <a class="dl" href="orcamento-loja-iguatemi.xlsx" download>Baixar planilha (.xlsx)</a>
</div></nav>

<main class="wrap">
  <section id="resumo">
    <h2>Resumo do orçamento</h2>
    <p class="sub">Mesma estrutura da planilha original. Clique no nome do item para ver os detalhes, ou em "Comprar" para abrir o anúncio.</p>
    <div class="alert"><strong>Antes de pagar cada pedido:</strong> coloque o CEP <strong>{D.CEP}</strong> no carrinho e confira a data prevista. Só feche se a data for até 15/12. Se não for, use o Plano B do item. A previsão por CEP não pôde ser consultada automaticamente: as lojas só mostram a data no carrinho. {n_verif} de 13 itens tiveram estoque e preço conferidos na página da loja em 08/12 (os esgotados foram trocados). Os cabides (Mercado Livre, que bloqueia leitura automática) precisam ser conferidos no link.</div>
    <div class="tablewrap">
      <table>
        <thead><tr><th>#</th><th>Produto</th><th>Onde comprar</th><th class="c">Qtd.</th><th class="r">Preço unit.</th><th class="r">Subtotal</th><th class="c">Até 15/12</th><th class="c">Link</th></tr></thead>
        <tbody>{''.join(rows)}</tbody>
        <tfoot><tr><td colspan="5" class="r">TOTAL</td><td class="r">{brl(total)}</td><td colspan="2"></td></tr></tfoot>
      </table>
    </div>
  </section>

  <section id="itens">
    <h2>Itens escolhidos</h2>
    <p class="sub">Foto do anúncio quando a loja permite. Nos demais, foto ilustrativa de banco de imagens livre (Wikimedia Commons), com autor e licença indicados na foto.</p>
    <div class="grid">{''.join(cards)}</div>
  </section>

  <section id="custos">
    <h2>Para onde vai o dinheiro</h2>
    <p class="sub">Subtotal de cada item sobre o total de {brl(total)}.</p>
    <div class="bars">{''.join(bars)}</div>
  </section>

  <section id="cronograma">
    <h2>Cronograma para receber tudo até 15/12</h2>
    <p class="sub">Hoje é 08/12. Os itens de envio mais lento são pedidos primeiro.</p>
    <ol class="timeline">
      <li><span class="when">Ter 08/12 (hoje)</span><span>Pedidos online de prazo maior: <a href="#impressora-fiscal">impressora fiscal</a>, <a href="#impressora-etiquetas">impressora de etiquetas</a>, <a href="#notebook">notebook</a>, <a href="#cadeiras">cadeiras</a>, <a href="#aparador">aparador</a>, <a href="#tapete">tapete</a> e <a href="#arranjo">arranjos</a>. Lojas de suprimentos: <a href="#boletas">tags</a>, <a href="#papel-de-seda">papel de seda</a> e <a href="#alfinetes">alfinetes</a>. FULL no Mercado Livre: <a href="#cabides">cabides</a>. <a href="#manequim">Manequins</a>: ligar hoje para as lojas de Taguatinga; se não tiverem, pedir online.</span></li>
      <li><span class="when">Qua 09/12</span><span>Kalunga em Brasília: comprar ou retirar o <a href="#papel-de-ajuste">papel kraft</a> (e o papel de seda Ridet, se o do Mercado Livre atrasar).</span></li>
      <li><span class="when">Qui 10/12</span><span>Conferir todos os rastreios. Se algum mostrar previsão depois de 15/12, cancelar e acionar o Plano B local.</span></li>
      <li><span class="when">Sex 11 a Seg 14/12</span><span>Receber, montar o aparador e os manequins, instalar e testar as impressoras no notebook.</span></li>
      <li><span class="when">Ter 15/12</span><span>Loja equipada.</span></li>
    </ol>
  </section>

  <section id="links">
    <h2>Links indexados</h2>
    <p class="sub">Todos os endereços do orçamento. "a" é a compra principal e "b" é o Plano B. Os mesmos links estão na aba "Links indexados" da planilha.</p>
    <ol class="links">{''.join(links)}</ol>
  </section>

  <section id="premissas">
    <h2>Premissas</h2>
    <div class="alert">
      <p style="margin:0 0 6px"><strong>Boletas</strong> foram lidas como tags de preço de roupa, e <strong>papel de ajuste</strong> como papel kraft para marcar ajustes. Se for outra coisa, é só avisar que troco.</p>
      <p style="margin:0 0 6px"><strong>Impressora fiscal:</strong> com a NFC-e, qualquer térmica de 80 mm imprime o cupom. Confirme a compatibilidade com o sistema de PDV que a loja vai usar.</p>
      <p style="margin:0 0 6px"><strong>Cabides:</strong> mesmo modelo Kontuz Home do link da Magalu. A compra principal fica no Mercado Livre (loja oficial, FULL) para garantir o prazo, e a Magalu fica como Plano B.</p>
      <p style="margin:0"><strong>Não inclui:</strong> software de PDV/NFC-e, certificado digital, bobinas, etiquetas e ribbon, montagem, nem exigências do shopping.</p>
    </div>
  </section>
</main>
<footer><div class="wrap">Orçamento gerado em {D.DATA_PESQUISA}. Preços e prazos mudam todo dia: confira no link antes de comprar. Entrega: {e(D.ENDERECO)} · CEP {D.CEP}.</div></footer>
</body>
</html>
"""
with open(OUT, "w", encoding="utf-8") as f:
    f.write(page)
print("ok", os.path.abspath(OUT), len(page))
