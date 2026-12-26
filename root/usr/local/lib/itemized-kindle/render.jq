def html: @html;

def refresh_text:
  if $interval_minutes == "1" then
    "每分钟自动刷新"
  else
    "每 " + $interval_minutes + " 分钟自动刷新"
  end;

def due_text:
  if .due == null then
    "未填到期日"
  else
    (.due[5:7] + "/" + .due[8:10]) as $d
    | if .days == null then
        $d
      elif .days == 0 then
        $d + " · 今天到期"
      elif .days > 0 then
        $d + " · 还有 " + (.days | tostring) + " 天"
      else
        $d + " · 已过期 " + ((.days * -1) | tostring) + " 天"
      end
  end;

def card:
  "<td class='item'>"
  + "<div class='name'>" + (.product | html)
  + (if .variant != null and .variant != "" then
       " <span class='variant'>" + (.variant | html) + "</span>"
     else "" end)
  + (if .qty > 1 then
       " <span class='qty'>×" + (.qty | tostring) + "</span>"
     else "" end)
  + "</div>"
  + "<div class='due'>" + due_text + "</div>"
  + "</td>";

def rows:
  if length == 0 then
    ""
  else
    .[0:3] as $chunk
    | "<tr>"
      + ($chunk | map(card) | join(""))
      + (if ($chunk | length) < 3 then
           ([range(0; 3 - ($chunk | length))] | map("<td class='item empty-cell'></td>") | join(""))
         else "" end)
      + "</tr>"
      + (.[3:] | rows)
  end;

def section($name; $items):
  "<div class='section'>"
  + "<h2>" + $name + "</h2>"
  + (if ($items | length) == 0 then
       "<div class='empty'>暂无食材</div>"
     else
       "<table class='items'><tbody>" + ($items | rows) + "</tbody></table>"
     end)
  + "</div>";

def style:
  "<style>"
  + "html,body{background:#fff;color:#000;margin:0;padding:0;}"
  + "body{padding:24px 28px 18px;font-family:Helvetica,Arial,sans-serif;}"
  + ".kicker{font-size:16px;margin-bottom:2px;}"
  + "h1{font-size:40px;line-height:1.1;margin:0 0 6px;}"
  + ".topbar{width:100%;border-collapse:collapse;font-size:15px;margin-bottom:18px;}"
  + ".topbar td{padding:0;vertical-align:top;}"
  + ".topbar .right{text-align:right;}"
  + ".section{border:1px solid #000;border-radius:6px;padding:10px 14px 4px;margin-bottom:16px;}"
  + "h2{font-size:21px;margin:0 0 4px;}"
  + "table.items{width:100%;border-collapse:collapse;table-layout:fixed;}"
  + "td.item{width:33.33%;vertical-align:top;padding:9px 12px 9px 0;border-bottom:1px solid #000;}"
  + "div.name{font-size:21px;font-weight:bold;line-height:1.25;}"
  + "span.variant,span.qty{font-size:15px;font-weight:normal;}"
  + "div.due{font-size:15px;margin-top:3px;}"
  + "td.empty-cell{border-bottom:none;}"
  + "div.empty{font-size:17px;padding:8px 0;}"
  + ".footer{text-align:center;font-size:14px;margin-top:10px;}"
  + "@media (max-width:700px){body{padding:16px 16px 12px;}h1{font-size:34px;}div.name{font-size:19px;}div.due{font-size:14px;}td.item{padding-right:8px;}}"
  + "</style>";

def page($date; $updated; $title; $data):
  "<!DOCTYPE html>"
  + "<html lang='zh-CN'><head><meta charset='utf-8'>"
  + "<meta http-equiv='refresh' content='" + $refresh_seconds + "'>"
  + "<meta name='viewport' content='width=device-width, initial-scale=1'>"
  + "<title>" + ($title | html) + "</title>"
  + style
  + "</head><body>"
  + "<div class='kicker'>我的家</div>"
  + "<h1>" + ($title | html) + "</h1>"
  + "<table class='topbar'><tr><td>" + ($date | html) + "</td>"
  + "<td class='right'>上次更新 " + ($updated | html) + "</td></tr></table>"
  + section("冷藏"; [$data[] | select(.section == "冷藏")])
  + section("冷冻"; [$data[] | select(.section == "冷冻")])
  + "<div class='footer'>数据来自 Itemized · " + refresh_text + "</div>"
  + "</body></html>";

page($date; $updated; $title; .)
