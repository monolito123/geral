# -*- coding: utf-8 -*-
"""Gera orcamento-loja-iguatemi.xlsx a partir de dados.py."""
import sys, os
from openpyxl import Workbook
from openpyxl.styles import Font, PatternFill, Alignment, Border, Side
from openpyxl.utils import get_column_letter
from openpyxl.worksheet.table import Table, TableStyleInfo  # noqa: F401

sys.path.insert(0, os.path.dirname(__file__))
import dados as D

OUT = os.path.join(os.path.dirname(__file__), "..", "orcamento-loja-iguatemi.xlsx")

AZUL_CLARO = "D9E1F2"   # mesmo tom do modelo do OneDrive
AZUL_TXT = "1F3864"
PRATA = "D9D9D9"
PRATA_ESC = "595959"
AMARELO = "FFF2CC"
VERDE = "E2EFDA"
LARANJA = "FCE4D6"
VERMELHO = "F8CBAD"
BRL = 'R$ #,##0.00'

thin = Side(style="thin", color="000000")
hair = Side(style="thin", color="BFBFBF")
BORDA = Border(left=thin, right=thin, top=thin, bottom=thin)
BORDA_LEVE = Border(left=hair, right=hair, top=hair, bottom=hair)
CONF_FILL = {"alta": VERDE, "media": AMARELO, "baixa": VERMELHO}

wb = Workbook()

# ---------------------------------------------------------------- Aba 1: Orçamento (modelo original + colunas extras)
ws = wb.active
ws.title = "Orçamento"
cols = ["Produto", "Especificação", "Unidade", "Qtd.", "Marca / modelo", "Preço unit. (R$)", "Subtotal (R$)",
        "Observação", "Empresa / Loja", "Contato / Site",
        "Prazo de entrega (alvo: até 15/12)", "Chance de chegar até 15/12", "Estoque em 08/12", "Plano B (alternativa / entrega mais garantida)", "Link do Plano B"]
widths = [24, 46, 11, 7, 30, 14, 15, 44, 28, 18, 44, 13, 18, 44, 16]
for i, w in enumerate(widths, 1):
    ws.column_dimensions[get_column_letter(i)].width = w

ncol = len(cols)
last = get_column_letter(ncol)
ws.merge_cells(f"A1:{last}1")
ws["A1"] = "Orçamento custo benefício — Loja de roupas femininas · Iguatemi Brasília"
ws["A1"].font = Font(bold=True, size=14, color=AZUL_TXT)
ws["A1"].alignment = Alignment(horizontal="center", vertical="center")
ws["A1"].fill = PatternFill("solid", fgColor=AZUL_CLARO)
ws.row_dimensions[1].height = 26
ws.merge_cells(f"A2:{last}2")
ws["A2"] = (f"Pesquisa: {D.DATA_PESQUISA} · Prioridade máxima: entrega até {D.PRAZO_ALVO} · Entrega: {D.ENDERECO} · CEP {D.CEP} · "
            "Células amarelas (Qtd. e Preço) são editáveis: subtotais e total recalculam sozinhos. " + D.AVISO_CEP)
ws["A2"].font = Font(italic=True, size=9, color=PRATA_ESC)
ws["A2"].alignment = Alignment(horizontal="center", wrap_text=True)
ws.row_dimensions[2].height = 44

HR = 3
for c, h in enumerate(cols, 1):
    cell = ws.cell(row=HR, column=c, value=h)
    cell.font = Font(bold=True, color=AZUL_TXT)
    cell.fill = PatternFill("solid", fgColor=AZUL_CLARO if c <= 10 else PRATA)
    cell.alignment = Alignment(horizontal="center", vertical="center", wrap_text=True)
    cell.border = BORDA
ws.row_dimensions[HR].height = 36

first = HR + 1
for k, it in enumerate(D.ITENS):
    r = first + k
    vals = [it["produto"], it["espec"], it["unidade"], it["qtd"], it["marca"], it["preco"], None,
            it["obs"], it["loja"], "Abrir anúncio ↗",
            it["prazo"], D.CONF_TXT[it["confianca"]],
            D.ESTOQUE_TXT[D.ESTOQUE[it["slug"]]],
            f'{it["planob"]["txt"]} — {it["planob"]["preco"]}', "Abrir Plano B ↗"]
    for c, v in enumerate(vals, 1):
        cell = ws.cell(row=r, column=c, value=v)
        cell.border = BORDA
        cell.alignment = Alignment(vertical="top", wrap_text=True)
        cell.font = Font(size=10)
    ws.cell(row=r, column=7, value=f"=D{r}*F{r}")
    for c in (4, 6):
        ws.cell(row=r, column=c).fill = PatternFill("solid", fgColor=AMARELO)
    ws.cell(row=r, column=4).alignment = Alignment(horizontal="center", vertical="top")
    ws.cell(row=r, column=3).alignment = Alignment(horizontal="center", vertical="top", wrap_text=True)
    for c in (6, 7):
        ws.cell(row=r, column=c).number_format = BRL
    ws.cell(row=r, column=7).font = Font(size=10, bold=True)
    lk = ws.cell(row=r, column=10)
    lk.hyperlink = it["link"]
    lk.font = Font(size=10, color="0563C1", underline="single")
    lk2 = ws.cell(row=r, column=15)
    lk2.hyperlink = it["planob"]["link"]
    lk2.font = Font(size=10, color="0563C1", underline="single")
    cf = ws.cell(row=r, column=12)
    cf.fill = PatternFill("solid", fgColor=CONF_FILL[it["confianca"]])
    cf.alignment = Alignment(horizontal="center", vertical="top")
    cf.font = Font(size=10, bold=True)
    st = ws.cell(row=r, column=13)
    st.fill = PatternFill("solid", fgColor=VERDE if D.ESTOQUE[it["slug"]] == "ok" else LARANJA)
    st.alignment = Alignment(horizontal="center", vertical="top", wrap_text=True)
    ws.row_dimensions[r].height = 92
lastrow = first + len(D.ITENS) - 1
tot = lastrow + 1
ws.merge_cells(f"A{tot}:F{tot}")
ws[f"A{tot}"] = "TOTAL (13 itens, custo-benefício)"
ws[f"G{tot}"] = f"=SUM(G{first}:G{lastrow})"
for c in range(1, ncol + 1):
    cell = ws.cell(row=tot, column=c)
    cell.fill = PatternFill("solid", fgColor=AZUL_CLARO)
    cell.border = BORDA
    cell.font = Font(bold=True, size=12, color=AZUL_TXT)
ws[f"A{tot}"].alignment = Alignment(horizontal="right")
ws[f"G{tot}"].number_format = BRL
ws.row_dimensions[tot].height = 24
ws.freeze_panes = ws.cell(row=first, column=2)
ws.auto_filter.ref = f"A{HR}:{last}{lastrow}"
ws.sheet_view.zoomScale = 90
ws.page_setup.orientation = "landscape"
ws.page_setup.fitToWidth = 1
ws.page_setup.fitToHeight = 0
ws.sheet_properties.pageSetUpPr.fitToPage = True
TOTAL_REF = f"Orçamento!G{tot}"

# ---------------------------------------------------------------- Aba 2: Apresentação
ap = wb.create_sheet("Apresentação")
ap.sheet_view.showGridLines = False
for col, w in zip("ABCDEFGHI", [5, 28, 38, 26, 7, 15, 16, 14, 16]):
    ap.column_dimensions[col].width = w
ap.merge_cells("A1:I1")
ap["A1"] = "ORÇAMENTO — LOJA IGUATEMI BRASÍLIA"
ap["A1"].font = Font(bold=True, size=20, color="404040")
ap["A1"].alignment = Alignment(horizontal="left", vertical="center")
ap.row_dimensions[1].height = 34
ap.merge_cells("A2:I2")
ap["A2"] = f"Escolhas de melhor custo-benefício com foco em receber até {D.PRAZO_ALVO} · pesquisa de {D.DATA_PESQUISA}"
ap["A2"].font = Font(size=11, color=PRATA_ESC)

# KPIs
kpis = [("B4", "Investimento total", f"={TOTAL_REF}", BRL),
        ("D4", "Itens", 13, "0"),
        ("F4", "Chance alta de chegar a tempo", sum(1 for i in D.ITENS if i["confianca"] == "alta"), "0"),
        ("H4", "Prazo-alvo", D.PRAZO_ALVO, "@")]
for addr, label, val, fmt in kpis:
    col = addr[0]
    nxt = chr(ord(col) + 1)
    ap.merge_cells(f"{col}4:{nxt}4")
    ap.merge_cells(f"{col}5:{nxt}5")
    ap[f"{col}4"] = label
    ap[f"{col}4"].font = Font(size=9, bold=True, color=PRATA_ESC)
    ap[f"{col}5"] = val
    ap[f"{col}5"].number_format = fmt
    ap[f"{col}5"].font = Font(size=18, bold=True, color="1F1F1F")
    for rr in (4, 5):
        for cc in (col, nxt):
            ap[f"{cc}{rr}"].fill = PatternFill("solid", fgColor="EDEDED")
            ap[f"{cc}{rr}"].alignment = Alignment(horizontal="left", vertical="center", indent=1)
ap.row_dimensions[5].height = 30

hdr = ["#", "Item", "Produto escolhido", "Onde comprar", "Qtd.", "Preço unit.", "Subtotal", "Chance até 15/12", "Link"]
HR2 = 7
for c, h in enumerate(hdr, 1):
    cell = ap.cell(row=HR2, column=c, value=h)
    cell.font = Font(bold=True, color="FFFFFF")
    cell.fill = PatternFill("solid", fgColor="7F7F7F")
    cell.alignment = Alignment(horizontal="center", vertical="center", wrap_text=True)
ap.row_dimensions[HR2].height = 28
for k, it in enumerate(D.ITENS):
    r = HR2 + 1 + k
    src = first + k
    row = [it["n"], it["produto"], it["marca"], it["loja"], f"=Orçamento!D{src}", f"=Orçamento!F{src}",
           f"=Orçamento!G{src}", D.CONF_TXT[it["confianca"]], "Comprar ↗"]
    zebra = "F7F7F7" if k % 2 else "FFFFFF"
    for c, v in enumerate(row, 1):
        cell = ap.cell(row=r, column=c, value=v)
        cell.fill = PatternFill("solid", fgColor=zebra)
        cell.border = Border(bottom=hair)
        cell.alignment = Alignment(vertical="center", wrap_text=True, horizontal="center" if c in (1, 5, 8) else "left")
        cell.font = Font(size=10)
    ap.cell(row=r, column=2).font = Font(size=10, bold=True)
    for c in (6, 7):
        ap.cell(row=r, column=c).number_format = BRL
    ap.cell(row=r, column=8).fill = PatternFill("solid", fgColor=CONF_FILL[it["confianca"]])
    ap.cell(row=r, column=8).font = Font(size=10, bold=True)
    l = ap.cell(row=r, column=9)
    l.hyperlink = it["link"]
    l.font = Font(size=10, color="0563C1", underline="single")
    ap.row_dimensions[r].height = 34
tr = HR2 + 1 + len(D.ITENS)
ap.merge_cells(f"A{tr}:F{tr}")
ap[f"A{tr}"] = "TOTAL"
ap[f"A{tr}"].alignment = Alignment(horizontal="right", vertical="center")
ap[f"G{tr}"] = f"={TOTAL_REF}"
ap[f"G{tr}"].number_format = BRL
for c in range(1, 10):
    ap.cell(row=tr, column=c).fill = PatternFill("solid", fgColor="404040")
    ap.cell(row=tr, column=c).font = Font(bold=True, size=12, color="FFFFFF")
ap.row_dimensions[tr].height = 26
leg = tr + 2
ap[f"B{leg}"] = "Legenda da chance de chegar até 15/12 (pedido feito até 09/12):"
ap[f"B{leg}"].font = Font(bold=True, size=9)
for j, (k_, t) in enumerate([("alta", "Alta: loja física em Brasília ou FULL do Mercado Livre"),
                              ("media", "Média: envio pelo vendedor; confira a data com o CEP antes de pagar"),
                              ("baixa", "Baixa: móvel ou item volumoso; tenha o Plano B pronto")]):
    c = ap.cell(row=leg + 1 + j, column=2, value=D.CONF_TXT[k_])
    c.fill = PatternFill("solid", fgColor=CONF_FILL[k_])
    c.font = Font(bold=True, size=9)
    ap.merge_cells(start_row=leg + 1 + j, start_column=3, end_row=leg + 1 + j, end_column=9)
    ap.cell(row=leg + 1 + j, column=3, value=t).font = Font(size=9)
ap.page_setup.orientation = "landscape"
ap.sheet_properties.pageSetUpPr.fitToPage = True
ap.page_setup.fitToHeight = 0

# ---------------------------------------------------------------- Aba 3: Cronograma de compra
cr = wb.create_sheet("Cronograma de compra")
cr.sheet_view.showGridLines = False
for col, w in zip("ABCD", [18, 40, 60, 18]):
    cr.column_dimensions[col].width = w
cr["A1"] = "Como garantir tudo até 15/12"
cr["A1"].font = Font(bold=True, size=16, color="404040")
steps = [
    ("Ter 08/12 (hoje)", "Pedidos online de maior prazo",
     "Impressora fiscal, impressora de etiquetas, notebook, cadeiras e aparador (KaBuM), tapete e arranjos (MadeiraMadeira). Manequins: ligue hoje para as lojas de Taguatinga (Plano B); se não tiverem, peça online. Em cada um, informe o CEP 71503-504 no carrinho e só pague se a data for até 15/12. Se não for, use o Plano B.",
     "Itens 1, 2, 3, 9, 10, 11, 12, 13"),
    ("Ter 08/12 (hoje)", "Suprimentos (lojas online) e cabides",
     "Tags (SW Variedades), papel de seda (Creative Color), alfinetes (Armarinhos Larose) e cabides Kontuz (Mercado Livre FULL).",
     "Itens 4, 5, 7, 8"),
    ("Qua 09/12", "Kalunga em Brasília",
     "Compre na loja (ou pelo site, com retirada) o papel kraft. Aproveite para comprar o papel de seda Ridet se o do ML atrasar.",
     "Itens 5 e 6"),
    ("Qui 10/12", "Revisão dos rastreios",
     "Confira o rastreio de tudo. Se algum pedido mostrar previsão depois de 15/12, cancele e acione o Plano B local (Casa dos Manequins, Leroy Merlin, floricultura, loja de móveis).",
     "Todos"),
    ("Sex 11/12 a Seg 14/12", "Recebimento e montagem",
     "Monte o aparador e os manequins. Instale os drivers das impressoras no notebook e teste a NFC-e e as etiquetas.",
     "Todos"),
    ("Ter 15/12", "Prazo-alvo", "Loja equipada.", ""),
]
for c, h in enumerate(["Quando", "Etapa", "O que fazer", "Itens"], 1):
    cell = cr.cell(row=3, column=c, value=h)
    cell.font = Font(bold=True, color="FFFFFF")
    cell.fill = PatternFill("solid", fgColor="7F7F7F")
for k, s in enumerate(steps):
    for c, v in enumerate(s, 1):
        cell = cr.cell(row=4 + k, column=c, value=v)
        cell.alignment = Alignment(wrap_text=True, vertical="top")
        cell.border = BORDA_LEVE
    cr.cell(row=4 + k, column=1).font = Font(bold=True)
    cr.row_dimensions[4 + k].height = 60

# ---------------------------------------------------------------- Aba 4: Links indexados
lk = wb.create_sheet("Links indexados")
for col, w in zip("ABCD", [6, 34, 22, 90]):
    lk.column_dimensions[col].width = w
lk["A1"] = "Todos os links do orçamento"
lk["A1"].font = Font(bold=True, size=16, color="404040")
for c, h in enumerate(["Ref.", "Item", "Tipo", "Endereço"], 1):
    cell = lk.cell(row=3, column=c, value=h)
    cell.font = Font(bold=True, color="FFFFFF")
    cell.fill = PatternFill("solid", fgColor="7F7F7F")
r = 4
for it in D.ITENS:
    for tipo, url in (("Compra (escolha principal)", it["link"]), ("Plano B", it["planob"]["link"])):
        lk.cell(row=r, column=1, value=f'{it["n"]}{"a" if tipo.startswith("Compra") else "b"}')
        lk.cell(row=r, column=2, value=it["produto"])
        lk.cell(row=r, column=3, value=tipo)
        cell = lk.cell(row=r, column=4, value=url)
        cell.hyperlink = url
        cell.font = Font(color="0563C1", underline="single", size=9)
        r += 1
for nome, url in D.REFERENCIAS:
    lk.cell(row=r, column=1, value="ref")
    lk.cell(row=r, column=2, value=nome)
    lk.cell(row=r, column=3, value="Referência")
    cell = lk.cell(row=r, column=4, value=url)
    cell.hyperlink = url
    cell.font = Font(color="0563C1", underline="single", size=9)
    r += 1

# ---------------------------------------------------------------- Aba 5: Premissas e fontes
pr = wb.create_sheet("Premissas e fontes")
pr.column_dimensions["A"].width = 130
txt = [
    ("PREMISSAS", True),
    (f"• Pesquisa feita em {D.DATA_PESQUISA}. O varejo muda de preço todo dia: confira no link antes de pagar.", False),
    ("• 'Em estoque (conferido 08/12)': a página da loja (KaBuM, Kalunga ou MadeiraMadeira) mostrava o botão de compra e o preço em 08/12. Itens que estavam esgotados (Epson na Kalunga, Aparador Requinte, tapete do ML) foram trocados.", False),
    ("• 'Não conferível online': só os cabides (Mercado Livre, que bloqueia leitura automática). Confira estoque e preço no link. Tags, papel de seda, alfinetes e manequins do Mercado Livre estavam fora de estoque e foram trocados por lojas online com estoque conferido.", False),
    ("• " + D.AVISO_CEP + " A coluna 'Chance de chegar até 15/12' estima pelo tipo de envio (loja física, FULL, vendedor ou móvel).", False),
    ("• 'Boletas' = tag de papel para preço/tamanho. 'Papel de ajuste' = papel kraft para marcar ajustes. Se for outra coisa, me avise que troco.", False),
    ("• Impressora fiscal: com a NFC-e, qualquer térmica não fiscal de 80 mm imprime o cupom. Antes de comprar, confirme a compatibilidade com o sistema de PDV/NFC-e que a loja vai usar.", False),
    ("• Cabides: mesmo modelo Kontuz Home do link da Magalu. A compra principal é no Mercado Livre (loja oficial, FULL) pelo prazo; a Magalu fica como Plano B se a data servir.", False),
    ("• Não inclui: software de PDV/NFC-e, certificado digital, bobinas, rolo de etiquetas e ribbon, montagem, nem exigências do shopping (vitrine, piso, iluminação).", False),
    ("", False),
    ("ENDEREÇO DE ENTREGA", True),
    (f"• {D.ENDERECO} · CEP {D.CEP}. Verifique com a administração do shopping o horário de recebimento de mercadorias (doca).", False),
]
for k, (t, b) in enumerate(txt, 1):
    c = pr.cell(row=k, column=1, value=t)
    c.font = Font(bold=b, size=11 if b else 10)
    c.alignment = Alignment(wrap_text=True)

wb.save(OUT)
print("ok", os.path.abspath(OUT))
