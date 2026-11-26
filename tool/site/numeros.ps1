<#
.SYNOPSIS
  Números do site wareiot.com.br: visitas por semana, páginas, origem e país.
.DESCRIPTION
  Lê o Cloudflare Web Analytics (instalação automática na zona, ligado desde 14/10/2026)
  pela API GraphQL, com o token da conta pessoal guardado no cf.ps1. Não imprime token.
  Os números do Web Analytics são amostrados: valem como tendência, não como contagem exata.
  Instalações exatas só no Play Console (Estatísticas e Aquisição de usuários: lá aparece
  quantas vieram do site, porque os botões levam utm_source=site).
.EXAMPLE
  & ..\manutencao-xps\cf.ps1 usar pessoal pwsh -NoProfile -File tool/site/numeros.ps1
  & ..\manutencao-xps\cf.ps1 usar pessoal pwsh -NoProfile -File tool/site/numeros.ps1 -Dias 7
#>
param([int]$Dias = 28)
$ErrorActionPreference = "Stop"
if (-not $env:CLOUDFLARE_API_TOKEN) { throw "Rode pelo cf.ps1: cf.ps1 usar pessoal pwsh -File tool/site/numeros.ps1" }

$SiteTag = "fc2e4342bba84201b77cf764c0062010"   # wareiot.com.br no Web Analytics
$h = @{ Authorization = "Bearer $env:CLOUDFLARE_API_TOKEN"; "Content-Type" = "application/json" }
$q = @'
query($a:String!,$t:String!,$d0:Date!,$d1:Date!){viewer{accounts(filter:{accountTag:$a}){
 dia: rumPageloadEventsAdaptiveGroups(limit:400,filter:{siteTag:$t,date_geq:$d0,date_leq:$d1},orderBy:[date_ASC]){sum{visits} dimensions{date}}
 pag: rumPageloadEventsAdaptiveGroups(limit:20,filter:{siteTag:$t,date_geq:$d0,date_leq:$d1},orderBy:[sum_visits_DESC]){sum{visits} dimensions{requestPath}}
 ref: rumPageloadEventsAdaptiveGroups(limit:15,filter:{siteTag:$t,date_geq:$d0,date_leq:$d1},orderBy:[sum_visits_DESC]){sum{visits} dimensions{refererHost}}
 pais: rumPageloadEventsAdaptiveGroups(limit:10,filter:{siteTag:$t,date_geq:$d0,date_leq:$d1},orderBy:[sum_visits_DESC]){sum{visits} dimensions{countryName}}
 apar: rumPageloadEventsAdaptiveGroups(limit:5,filter:{siteTag:$t,date_geq:$d0,date_leq:$d1},orderBy:[sum_visits_DESC]){sum{visits} dimensions{deviceType}}
}}}
'@
$d0 = (Get-Date).AddDays(-$Dias).ToString("yyyy-MM-dd")
$d1 = (Get-Date).ToString("yyyy-MM-dd")
$body = @{ query = $q; variables = @{ a = $env:CLOUDFLARE_ACCOUNT_ID; t = $SiteTag; d0 = $d0; d1 = $d1 } } | ConvertTo-Json -Depth 5
$r = Invoke-RestMethod -Method Post -Uri "https://api.cloudflare.com/client/v4/graphql" -Headers $h -Body $body
if ($r.errors) { throw ("GraphQL: " + ($r.errors | ConvertTo-Json -Compress)) }
$x = $r.data.viewer.accounts[0]

$total = ($x.dia | Measure-Object -Property { $_.sum.visits } -Sum).Sum
Write-Host ""
Write-Host "wareiot.com.br · $d0 a $d1 · $([int]$total) visitas (amostra)" -ForegroundColor Cyan

Write-Host "`nPor semana (início na segunda)"
$x.dia | Group-Object { $d = [datetime]$_.dimensions.date; $d.AddDays(-(([int]$d.DayOfWeek + 6) % 7)).ToString("yyyy-MM-dd") } |
  Sort-Object Name |
  ForEach-Object { "  {0}  {1,5}" -f ([datetime]$_.Name).ToString("dd/MM"), ($_.Group | Measure-Object -Property { $_.sum.visits } -Sum).Sum }

function Lista($titulo, $itens, $campo, $vazio) {
  Write-Host "`n$titulo"
  $itens | ForEach-Object {
    $nome = $_.dimensions.$campo
    if (-not $nome) { $nome = $vazio }
    "  {0,5}  {1}" -f $_.sum.visits, $nome
  }
}
Lista "Páginas"            $x.pag  "requestPath" "?"
Lista "De onde vieram"     $x.ref  "refererHost" "(direto, app ou sem origem)"
Lista "País"               $x.pais "countryName" "?"
Lista "Aparelho"           $x.apar "deviceType"  "?"
Write-Host "`nInstalações: Play Console > Estatísticas; vindas do site: Aquisição de usuários (utm_source=site)." -ForegroundColor DarkGray
