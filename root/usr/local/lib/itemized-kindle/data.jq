def all_locations: ($locations[0].locations // []);
def all_items: ($items[0].items // []);

def location_map:
  reduce all_locations[] as $l ({}; .[($l.id | tostring)] = $l);

def root_by_id($s):
  if ($s // "") == "" then null
  else
    (try ($s | tonumber) catch null) as $n
    | if $n == null then null
      else ([all_locations[] | select(.id == $n)][0] // null)
      end
  end;

def selected_root:
  root_by_id($root)
  // ([all_locations[] | select(.hierarchy_name == "客厅 > 冰箱")][0] // null);

# Walk from a location up to the selected root. The chain stops at the root,
# so freezer flags above the selected root do not affect the section.
def chain_to_root($map; $root_id):
  def walk($depth):
    if . == null or $depth <= 0 then []
    else
      . as $l
      | [$l]
        + (if $l.id == $root_id then []
           else ($map[($l.parent_id | tostring)] // null)
                | walk($depth - 1)
           end)
    end;
  walk(64);

def section_for($l; $map; $root_id):
  ($l | chain_to_root($map; $root_id)) as $chain
  | if any($chain[]; .id == $root_id) then
      if any($chain[]; .is_freezer == true) then "冷冻" else "冷藏" end
    else
      null
    end;

def sections($map; $root_id):
  reduce all_locations[] as $l ({};
    (section_for($l; $map; $root_id)) as $section
    | if $section == null then .
      else .[($l.id | tostring)] = $section
      end
  );

def rows($sections):
  [
    all_items[]
    | select(.location_id != null)
    | . as $item
    | ($sections[($item.location_id | tostring)] // null) as $section
    | select($section != null)
    | $item + {section: $section}
  ]
  | sort_by([.section, .product_id, .variant_id])
  | group_by([.section, .product_id, .variant_id])
  | map({
      section: .[0].section,
      product: (.[0].product_name // ""),
      variant: (.[0].variant_name // null),
      qty: length,
      due: ([.[] | .due_on_date | select(. != null and . != "")] | if length > 0 then min else null end)
    })
  | map(. as $row
      | ($row.due) as $due
      | $row + {
          days: (if $due == null then null
                 else
                   (((($due + "T00:00:00Z") | fromdateiso8601)
                     - (($today + "T00:00:00Z") | fromdateiso8601)) / 86400 | floor)
                 end)
        })
  | sort_by([
      (if .section == "冷藏" then 0 else 1 end),
      (if .due == null then 1 else 0 end),
      (.due // ""),
      ((.product // "") | ascii_downcase),
      ((.variant // "") | ascii_downcase)
    ]);

selected_root as $r
| if $r == null then
    {title: "冰箱看板", root_id: null, rows: []}
  else
    (location_map) as $map
    | (sections($map; $r.id)) as $tree_sections
    | {
        title: (
          ($map[($r.parent_id | tostring)] // null) as $parent
          | if $parent == null then $r.name
            else ($parent.name + $r.name)
            end
        ),
        root_id: $r.id,
        rows: rows($tree_sections)
      }
  end
