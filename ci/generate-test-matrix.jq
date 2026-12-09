
def xcontains($element):
	. as $input |
	$element | to_entries | map($input[.key] == .value) | all
;

def unseen:
	[ (.singles | length), (.pairs | length) ]
;

def multiply:
	reduce .[] as $i (1; . * $i)
;

.["build-dist"] as $dist
| (.push.exclude // []) as $nopush
| [(.["fresh-dist"] // []) | .[] | select([ xcontains($nopush[]) ] | any | not)] as $fresh
| if $ARGS.named["job"] == "push-data"
then
	[ [ $fresh[].os ] | unique[] | . as $os
		| { "os": $os, "arch": [ $dist | map(select(.os == $os)) | .[] | [ . ] | select(all(contains($nopush[]) | not)) | .[].arch ] } ]
elif $ARGS.named["job"] == "push"
then
	[ $fresh[].os ] | unique
else
.[$ARGS.named.job]
| if . == null then error("Unknown job") end
| ( .count | if type == "object" then . else null end ) as $group_counts
| ( $ARGS.named.count // ( .count | if type == "object" then add else . end ) | tonumber ) as $count
| (.exclude // []) as $exclude
| .["upgrade-to-from"] as $upgrades
| ( $ARGS.named.seed // 42 | tonumber ) as $seed
| [ limit($count + 1; $seed % 2147483646 + 1 | recurse(. * 48271 % 2147483647)) ][1:] as $random

| del(.count, .exclude, .["upgrade-to-from"])
| . as $def

| [
	[ $dist | map({ dist: . }) ]
		+ [ keys_unsorted[] as $k | [ { $k: .[$k] | keys_unsorted[] } ] ]
	| combinations
	| add
	| { os: .dist.os, arch: .dist.arch } + .
	| if .install == "upgrade" then .["data-from"] = ($upgrades[.os] // [])[] end
	| select([$exclude[] as $e | xcontains($e)] | any | not)
]

| [ .[]
	| .dist as $d
	| ( [ to_entries[] | [.] | from_entries ] ) as $singles
	| ( [ to_entries[] | $def[ .key ][ .value ] // 1 ] | multiply ) as $multiply
	| if ( $fresh | any(xcontains($d)) ) then .["fresh-image"] = true end
	| if ( [ $nopush[] as $np | $d | xcontains($np) ] | any ) then .nopush = true end
	| {
		r: .,
		group: ( if .install == "upgrade" then "upgrade" else "fresh-install" end ),
		m: $multiply,
		singles: ( if ( $fresh | length ) > 0 and ( .["fresh-image"] | not ) then [] else $singles end ),
		pairs: [ $singles | range(0; length) as $i | range($i + 1; length) as $j | [.[$i], .[$j]] ],
		pairs_m: ( if .["fresh-image"] then 2 else 1 end )
	}
]

| if $count > length then debug("There are only \(length) input records, not \($count)") end
| reduce range([ $count, length ] | min) as $n (.;
	if length > $n then
		( .[$n:] | map(unseen) | max ) as $max
		| [ range($n; length) as $i | .[$i] as $r | select(($r | unseen | [.[0], .[1] * $r.pairs_m ]) >= $max) | range($r.m) | $i ] as $list

		| $list[ $random[$n] % ($list | length) ] as $selected_index
		| .[$selected_index] as $selected
		| .[$selected_index] = .[$n]
		| .[$n] = $selected
		| del(.[$n].r.dist)

		# if we already produced $group_counts for the group, drop the group from remaining candidates
		| .[$n].group_position = first((.[range($n - 1; -1; -1)] | select(.group == $selected.group) | .group_position ), 0 ) + 1
		| if .[$n].group_position >= ( $group_counts[$selected.group] // infinite ) then
			.[$n + 1:] |= map(select(.group != $selected.group))
		end

		| reduce range($n + 1; length) as $i (.;
			.[$i].singles -= $selected.singles
			| .[$i].pairs -= $selected.pairs
		)
	end
)
| .[:$count]
| map(.r)
| sort_by(.[])

end
