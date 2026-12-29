# Two layouts that place themselves: states in a row with arrows between any of them, and a
# layered graph of nodes.

const _INK, _MUTED, _RULE = "#172630", "#53636c", "#d5dee1"
const _ACCENTS = ["#2879a0", "#427e68", "#356caa", "#ad652e", "#705a91"]
const _FILLS = ["#eef7f9", "#f1f7f3", "#edf3fa", "#fbf7f2", "#f4f1f8"]
const _SINK = "#656d70"

# Rough width of `s` in Arial.
_textwidth(s, size; bold=false) = (bold ? 0.6 : 0.54) * size * length(s)
_plain(raw) = String(first(_label(raw)))
_clip(s, n) = length(s) <= n ? String(s) : first(s, n - 1) * "…"

function _header!(d, title, subtitle)
    text!(d, 70, 43, title; size=26, bold=true, color=_INK)
    isempty(subtitle) || text!(d, d.width - 70, 43, subtitle; size=16, color=_MUTED, anchor=:end)
    line!(d, 70, 76, d.width - 70, 76; stroke=_RULE, width=2)
end

# Filled arrow head with its tip at (x, y), pointing along (ux, uy).
function _head!(d, x, y, ux, uy; color, head=11)
    bx, by = x - head * ux, y - head * uy
    path!(d, "M$x $y L$(bx - 0.45head * uy) $(by + 0.45head * ux) " *
             "L$(bx + 0.45head * uy) $(by - 0.45head * ux) Z"; stroke=color, width=1, fill=color)
end

_getkey(e, key, default) = haskey(e, key) ? getfield(e, key) : default

"""
    flow_diagram(states, transitions; title="State transition model", subtitle="", sink=nothing,
                 cards=[]) -> Diagram

Draw `states` (a vector of `id => name` pairs) in a row, with an arrow for each of
`transitions`: NamedTuples `(from, to, label)`, optionally with `detail` (a second line) and
`dashed`. Any number of states, in any direction: a transition to the next state is a straight
arrow, one that skips states goes over the top, and one that goes back runs underneath.

Transitions into `sink`, a state id, share one line along the bottom.

Each of `cards` is a NamedTuple `(title, lines)`, optionally with `note`, drawn in columns
below the states. With `formula`, a vector of lines, the cards take the full width: formulas on
the left, wrapped if they are long and indented as they are given, and `lines` on the right.

Labels, details and the lines of cards can carry a TeX form after ` ~ `, as in
[`state_diagram`](@ref). In a card it counts as one only if it has a `\$` in it, so that
`"β ~ Exponential(1)"` is left alone. [`save_typeset`](@ref) typesets it.

```julia
flow_diagram([:S => "Susceptible", :I => "Infectious"],
             [(from=:S, to=:I, label="infection"), (from=:I, to=:S, label="recovery")])
```
"""
function flow_diagram(states, transitions; title="State transition model", subtitle="",
                      sink=nothing, cards=[])
    ids = [string(first(s)) for s in states]
    labels = [string(last(s)) for s in states]
    isempty(ids) && throw(ArgumentError("give at least one state"))
    allunique(ids) || throw(ArgumentError("duplicate state"))
    edges = map(collect(transitions)) do e
        a, b = findfirst(==(string(e.from)), ids), findfirst(==(string(e.to)), ids)
        (a === nothing || b === nothing) &&
            throw(ArgumentError("unknown state in $(e.from) -> $(e.to)"))
        (; a, b, label=string(e.label), detail=string(_getkey(e, :detail, "")),
           dashed=Bool(_getkey(e, :dashed, false)))
    end
    k = sink === nothing ? 0 : findfirst(==(string(sink)), ids)
    k === nothing && throw(ArgumentError("unknown state $sink"))
    # the sink is drawn last, whatever its place in the numbering
    order = [filter(!=(k), eachindex(ids)); k == 0 ? Int[] : [k]]
    place = invperm(order)
    n = length(order)
    span(e) = (place[e.a], place[e.b])

    into_sink = filter(e -> e.b == k, edges)
    rest = filter(e -> e.b != k, edges)
    straight = filter(e -> place[e.b] == place[e.a] + 1, rest)
    allunique(span.(straight)) || throw(ArgumentError("two transitions between the same states"))
    over = filter(e -> place[e.b] > place[e.a] + 1 || e.a == e.b, rest)
    under = filter(e -> place[e.b] < place[e.a], rest)

    cardw = [max(120.0, 40 + _textwidth(labels[s], 19), 40 + _textwidth(ids[s], 32; bold=true)) for s in order]
    gap = fill(n > 1 && k != 0 ? 60.0 : 40.0, max(n - 1, 0))
    for e in straight
        gap[place[e.a]] = max(80.0, 34 + max(_textwidth(_plain(e.label), 16; bold=true),
                                             _textwidth(_plain(e.detail), 15)))
    end
    left = accumulate(+, [70.0; [cardw[i] + gap[i] for i in 1:(n - 1)]])
    wide = any(c -> !isempty(_getkey(c, :formula, ())), cards)
    width = max(wide ? 1140.0 : 700.0, left[end] + cardw[end] + 70, 160 + _textwidth(title, 26; bold=true) + _textwidth(subtitle, 16))

    above, n_above = _levels(over, span)
    below, n_below = _levels(under, span)
    top = 122.0 + 46n_above
    cardh = 96.0
    base = top + cardh
    bus = base + 34 + 46n_below
    ncols = wide ? 1 : max(1, floor(Int, (width - 140 + 18) / 398))
    cards = wide ? [_wide_card(c, width - 140) for c in cards] : cards
    cardlines = [max(length(c.lines), length(_getkey(c, :formula, ()))) for c in cards]
    cardtop = isempty(into_sink) ? base + 30 + 46n_below : bus + 52
    rows = [i:min(i + ncols - 1, length(cards)) for i in 1:ncols:length(cards)]
    rowh = [62.0 + 23maximum(cardlines[r]) for r in rows]
    height = cardtop + sum(rowh; init=0.0) + 18length(rows) + 10

    d = Diagram(ceil(Int, width), ceil(Int, height); title, description=_flow_text(ids, edges, cards))
    _header!(d, title, subtitle)
    colour(s) = s == k ? _SINK : _ACCENTS[mod1(place[s], length(_ACCENTS))]
    for (i, s) in enumerate(order)
        fill = s == k ? "#f1f2f1" : _FILLS[mod1(i, length(_FILLS))]
        rect!(d, left[i], top, cardw[i], cardh; radius=15, fill, stroke=colour(s), width=2.6)
        text!(d, left[i] + 20, top + 34, ids[s]; size=32, color=colour(s), bold=true)
        text!(d, left[i] + 20, top + 71, labels[s]; size=19, color=_INK)
    end
    for e in straight
        i = place[e.a]
        x1, x2, y = left[i] + cardw[i] + 7, left[i + 1] - 7, top + cardh / 2
        line!(d, x1, y, x2 - 9, y; stroke=colour(e.a), width=4.4, dash=e.dashed ? "9 9" : nothing)
        _head!(d, x2, y, 1, 0; color=colour(e.a), head=13)
        mid = (x1 + x2) / 2
        _model_text!(d, mid, y - 22, e.label; size=16, color=_INK, bold=true, anchor=:middle)
        isempty(e.detail) || _model_text!(d, mid, y + 24, e.detail; size=15, color=_MUTED, anchor=:middle)
    end
    _arcs!(d, over, above, span, left, cardw, top, -1, colour)
    isempty(into_sink) || _bus!(d, into_sink, ids, place, left, cardw, base, bus)
    _arcs!(d, under, below, span, left, cardw, base, 1, colour)

    y = cardtop
    for (r, h) in zip(rows, rowh)
        w = (width - 140 - 18(ncols - 1)) / ncols
        for (col, i) in enumerate(r)
            _card!(d, 70 + (col - 1) * (w + 18), y, w, h, cards[i], mod1(i, length(_ACCENTS)))
        end
        y += h + 18
    end
    d
end

# Give arcs that overlap different heights, the short ones nearest the states.
function _levels(edges, span)
    level = zeros(Int, length(edges))
    for i in sortperm(edges; by=e -> abs(span(e)[2] - span(e)[1]))
        lo, hi = minmax(span(edges[i])...)
        taken = [level[j] for j in eachindex(edges) if level[j] > 0 && j != i &&
                 (((a, b) = minmax(span(edges[j])...)); a <= hi && lo <= b)]
        level[i] = something(findfirst(l -> !(l in taken), 1:(length(taken) + 1)))
    end
    level, maximum(level; init=0)
end

# Arcs that leave and enter the cards at height `y`, on the side `dir` (-1 above, 1 below).
function _arcs!(d, edges, levels, span, left, cardw, y, dir, colour)
    # spread the ends along each card, so that arcs do not share a foot
    feet = Dict{Tuple{Int,Int},Float64}()
    for s in eachindex(left)
        ends = [(i, side) for (i, e) in enumerate(edges) for side in 1:2 if span(e)[side] == s]
        sort!(ends; by=((i, side),) -> (span(edges[i])[3 - side], side))
        for (j, key) in enumerate(ends)
            feet[key] = left[s] + cardw[s] * j / (length(ends) + 1)
        end
    end
    for i in sortperm(levels; rev=true)
        e = edges[i]
        x1, x2 = feet[(i, 1)], feet[(i, 2)]
        far = y + dir * (12 + 46levels[i] - 20)
        s = sign(x2 - x1)
        r = min(10.0, abs(x2 - x1) / 2)
        path!(d, "M$x1 $(y + 4dir) V$(far - r * dir) Q$x1 $far $(x1 + r * s) $far H$(x2 - r * s) " *
                 "Q$x2 $far $x2 $(far - r * dir) V$(y + 13dir)";
              stroke=colour(e.a), width=3, dash=e.dashed ? "9 9" : nothing)
        _head!(d, x2, y + 5dir, 0, -dir; color=colour(e.a))
        label = _joined(e.label, " ", e.detail)
        w = _textwidth(_plain(label), 15; bold=true) + 12
        mid = (x1 + x2) / 2
        rect!(d, mid - w / 2, far - 10, w, 20; fill="white")
        _model_text!(d, mid, far, label; size=15, color=_INK, bold=true, anchor=:middle)
    end
end

# A label and its detail on one line, in TeX too if either has a TeX form.
function _joined(label, sep, detail)
    isempty(detail) && return label
    (a, ta), (b, tb) = _label(label), _label(detail)
    ta === tb === nothing && return a * sep * b
    a * sep * b * " ~ " * something(ta, _texescape(a)) * sep * something(tb, _texescape(b))
end

function _bus!(d, edges, ids, place, left, cardw, base, bus)
    colour = "#ad652e"
    foot(s) = left[place[s]] + (length(edges) == 1 ? 0.5 : 0.35) * cardw[place[s]]
    target = foot(edges[1].b)
    xs = sort(unique(foot(e.a) for e in edges))
    path!(d, "M$(xs[1]) $(base + 4) V$(bus - 9) Q$(xs[1]) $bus $(xs[1] + 9) $bus H$(target - 9) " *
             "Q$target $bus $target $(bus - 9) V$(base + 14)"; stroke=colour, width=3.4)
    for x in xs[2:end]
        line!(d, x, base + 4, x, bus; stroke=colour, width=3.4)
        circle!(d, x, bus, 4; fill=colour)
    end
    _head!(d, target, base + 5, 0, -1; color=colour)
    kinds = unique((e.label, e.detail) for e in edges)
    label = if length(kinds) == 1
        _joined(kinds[1][1], ": ", kinds[1][2])
    else
        join(["$(ids[e.a]): $(_plain(e.label))" for e in edges], ", ")
    end
    _model_text!(d, xs[1] + 14, bus + 21, label; size=16, color=colour, bold=true)
end

function _card!(d, x, y, w, h, card, i)
    rect!(d, x, y, w, h; radius=13, fill=_FILLS[i], stroke=_ACCENTS[i], width=1.6)
    text!(d, x + 18, y + 25, card.title; size=17, color=_ACCENTS[i], bold=true)
    note = string(_getkey(card, :note, ""))
    isempty(note) || text!(d, x + w - 18, y + 25, note; size=14, color=_MUTED, anchor=:end)
    formula = _getkey(card, :formula, ())
    for (j, raw) in enumerate(formula)
        l, latex = _card_label(raw)
        indent = length(l) - length(lstrip(l))
        text!(d, x + 18 + 5indent, y + 31 + 23j, lstrip(l); latex, size=15, color=_INK)
    end
    at = isempty(formula) ? 18.0 : _FORMULA_SHARE * w
    isempty(formula) || isempty(card.lines) ||
        line!(d, x + at - 14, y + 44, x + at - 14, y + h - 16; stroke=_RULE, width=1.5)
    room = floor(Int, (w - at - 18) / (0.5 * 15))
    for (j, raw) in enumerate(card.lines)
        l, latex = _card_label(raw)
        text!(d, x + at, y + 31 + 23j, _clip(l, room); latex, size=15, color=isempty(formula) ? _INK : _MUTED)
    end
end

# A card's line with its TeX form, if it has one: `plain ~ TeX`, where the TeX has a `$`.
# Without one the ` ~ ` stays, as in "β ~ Exponential(1)".
function _card_label(raw)
    raw = string(raw)
    dollar = findfirst('$', raw)
    dollar === nothing && return raw, nothing
    at = findlast(" ~ ", raw[1:prevind(raw, dollar)] * " ")
    at === nothing && return raw, nothing
    String(rstrip(raw[1:prevind(raw, first(at))])), String(strip(raw[last(at):end]))
end

const _FORMULA_SHARE = 0.6
# The same card with its formula broken into lines that fit.
function _wide_card(c, w)
    room = floor(Int, ((isempty(c.lines) ? 1.0 : _FORMULA_SHARE) * w - 36) / (0.5 * 15))
    formula = reduce(vcat, [_card_label(l)[2] === nothing ? _wrap(string(l), room) : [string(l)]
                            for l in _getkey(c, :formula, ())]; init=String[])
    (; c.title, c.lines, note=_getkey(c, :note, ""), formula)
end
function _wrap(l, room)
    out = String[]
    indent = " "^(length(l) - length(lstrip(l)))
    while length(l) > room
        chars = collect(l)
        at = findlast(i -> chars[i] == ' ' && i > length(indent) + 8, 1:room)
        at === nothing && break
        push!(out, String(chars[1:(at - 1)]))
        l = indent * " "^8 * String(chars[(at + 1):end])
    end
    push!(out, l)
end

function _flow_text(ids, edges, cards)
    out = ["$(ids[e.a]) -> $(ids[e.b]): $(_plain(e.label))" *
           (isempty(e.detail) ? "" : ", " * _plain(e.detail)) for e in edges]
    for c in cards
        note = string(_getkey(c, :note, ""))
        push!(out, c.title * (isempty(note) ? "" : " ($note)") * ":")
        append!(out, "  " .* first.(_card_label.(_getkey(c, :formula, ()))))
        append!(out, "  " .* first.(_card_label.(c.lines)))
    end
    join(out, "\n")
end

"""
    graph_diagram(nodes, edges; title="Model", subtitle="", per_row=6) -> Diagram

Draw a directed graph from top to bottom. `nodes` is a vector of NamedTuples `(id, label)`,
optionally with `detail` (a second line) and `kind`, which sets the look:

- `:parameter` (the default): white, rounded
- `:latent`: white, dashed
- `:observed`: shaded
- `:data`: square, grey
- `:term`: square, tinted; a term of the density that is not a variable
- `:derived`: no outline

`edges` is a vector of `from => to` pairs of ids. A row of more than `per_row` nodes is split.
Throws `ArgumentError` if the graph has a cycle.

```julia
graph_diagram([(id=:mu, label="μ", detail="Normal(0, 1)"), (id=:y, label="y", kind=:observed)],
              [:mu => :y])
```
"""
function graph_diagram(nodes, edges; title="Model", subtitle="", per_row::Integer=6)
    ids = [Symbol(v.id) for v in nodes]
    isempty(ids) && throw(ArgumentError("give at least one node"))
    allunique(ids) || throw(ArgumentError("duplicate node"))
    index = Dict(id => i for (i, id) in enumerate(ids))
    links = unique(map(collect(edges)) do (a, b)
        haskey(index, Symbol(a)) && haskey(index, Symbol(b)) || throw(ArgumentError("unknown node in $a -> $b"))
        (index[Symbol(a)], index[Symbol(b)])
    end)
    details = [string(_getkey(v, :detail, "")) for v in nodes]
    kinds = [_getkey(v, :kind, :parameter) for v in nodes]
    layer = _split_rows(_layers(length(ids), links), links, per_row)

    # an edge that crosses rows gets a narrow stand-in on each, which the ordering makes room for
    row = copy(layer)
    size_of(i) = max(90.0, 30 + _textwidth(string(nodes[i].label), 20; bold=true), 30 + _textwidth(details[i], 14))
    w = Float64[size_of(i) for i in eachindex(ids)]
    chains = map(links) do (a, b)
        chain = [a]
        for r in (layer[a] + 1):(layer[b] - 1)
            push!(row, r); push!(w, 10.0); push!(chain, length(row))
        end
        push!(chain, b)
    end
    segments = [(c[j], c[j + 1]) for c in chains for j in 1:(length(c) - 1)]
    rows = _order(row, segments)
    x = _place(rows, w, segments)
    width = max(560.0, maximum(x .+ w ./ 2) + 60, 160 + _textwidth(title, 26; bold=true) + _textwidth(subtitle, 16))
    x .+= (width - 60 - maximum(x .+ w ./ 2)) / 2
    h, step = 58.0, 122.0
    y(i) = 112 + step * (row[i] - 1)
    d = Diagram(ceil(Int, width), ceil(Int, 112 + step * (length(rows) - 1) + h + 36); title,
                description=_graph_text(ids, nodes, details, links))
    _header!(d, title, subtitle)
    for c in chains
        x1, y1 = x[c[1]], y(c[1]) + h
        path = "M$x1 $y1"
        for i in c[2:end]
            last_one = i == c[end]
            x2, y2 = x[i], y(i) - (last_one ? 10 : 0)
            path *= " C$x1 $(y1 + 30) $x2 $(y2 - 30) $x2 $y2"
            x1, y1 = x2, y2
            last_one || (path *= " V$(y1 + h)"; y1 += h)
        end
        path!(d, path; stroke="#8a999f", width=1.8)
        _head!(d, x1, y1 + 9, 0, 1; color="#8a999f", head=10)
    end
    for i in eachindex(ids)
        _node!(d, x[i] - w[i] / 2, y(i), w[i], h, string(nodes[i].label), details[i], kinds[i])
    end
    d
end

function _node!(d, x, y, w, h, label, detail, kind)
    radius, fill, stroke, dash = kind === :parameter ? (26, "white", _ACCENTS[1], nothing) :
        kind === :latent ? (26, "white", _ACCENTS[5], "6 5") :
        kind === :observed ? (26, "#d9e7ec", _ACCENTS[1], nothing) :
        kind === :data ? (4, "#f1f2f1", _SINK, nothing) :
        kind === :term ? (4, _FILLS[4], _ACCENTS[4], nothing) :
        kind === :derived ? (4, "white", "none", nothing) :
        throw(ArgumentError("unknown kind of node: $kind"))
    if dash === nothing
        rect!(d, x, y, w, h; radius, fill, stroke, width=2)
    else
        r = radius
        path!(d, "M$(x + r) $y H$(x + w - r) Q$(x + w) $y $(x + w) $(y + r) V$(y + h - r) " *
                 "Q$(x + w) $(y + h) $(x + w - r) $(y + h) H$(x + r) Q$x $(y + h) $x $(y + h - r) " *
                 "V$(y + r) Q$x $y $(x + r) $y Z"; stroke, width=2, fill, dash)
    end
    mid = x + w / 2
    text!(d, mid, y + (isempty(detail) ? h / 2 : 21), label; size=20, color=_INK, bold=true, anchor=:middle)
    isempty(detail) || text!(d, mid, y + 41, detail; size=14, color=_MUTED, anchor=:middle)
end

# Rows: every node below all the nodes that point to it, and a source just above its first use.
function _layers(n, links)
    layer = ones(Int, n)
    for pass in 0:n
        moved = false
        for (a, b) in links
            layer[b] <= layer[a] && (layer[b] = layer[a] + 1; moved = true)
        end
        moved || break
        pass == n && throw(ArgumentError("the graph has a cycle"))
    end
    targets = Set(last.(links))
    for i in 1:n
        i in targets && continue
        uses = [layer[b] for (a, b) in links if a == i]
        isempty(uses) || (layer[i] = minimum(uses) - 1)
    end
    layer
end

function _split_rows(layer, links, per_row)
    out, offset = copy(layer), 0
    for r in 1:maximum(layer)
        members = findall(==(r), layer)
        # nodes used together stay together
        sort!(members; by=i -> (minimum(b for (a, b) in links if a == i; init=typemax(Int)), i))
        parts = max(1, cld(length(members), per_row))
        for (j, i) in enumerate(members)
            out[i] = r + offset + div((j - 1) * parts, max(length(members), 1))
        end
        offset += parts - 1
    end
    out
end

# Order each row by the mean position of the nodes it is joined to, to undo crossings.
function _order(row, segments)
    rows = [findall(==(r), row) for r in 1:maximum(row)]
    pos = zeros(length(row))
    settle!(r) = for (j, i) in enumerate(r)
        pos[i] = (j - 0.5) / length(r)
    end
    foreach(settle!, rows)
    for pass in 1:12
        down = isodd(pass)
        for r in (down ? rows : reverse(rows))
            key = Dict(i => begin
                near = [pos[down ? a : b] for (a, b) in segments if (down ? b : a) == i]
                isempty(near) ? pos[i] : sum(near) / length(near)
            end for i in r)
            sort!(r; by=i -> key[i], alg=MergeSort)
            settle!(r)
        end
    end
    rows
end

# Horizontal centres: each node near the mean of its neighbours, without overlaps.
function _place(rows, w, segments)
    x = zeros(length(w))
    space(a, b) = (w[a] + w[b]) / 2 + 24
    for r in rows, j in 2:length(r)
        x[r[j]] = x[r[j - 1]] + space(r[j - 1], r[j])
    end
    for r in rows
        x[r] .-= (x[r[1]] + x[r[end]]) / 2
    end
    for pass in 1:20, r in (isodd(pass) ? rows : reverse(rows))
        want = map(r) do i
            near = [x[a == i ? b : a] for (a, b) in segments if a == i || b == i]
            isempty(near) ? x[i] : sum(near) / length(near)
        end
        lo, hi = copy(want), copy(want)
        for j in 2:length(r)
            lo[j] = max(want[j], lo[j - 1] + space(r[j - 1], r[j]))
        end
        for j in (length(r) - 1):-1:1
            hi[j] = min(want[j], hi[j + 1] - space(r[j], r[j + 1]))
        end
        x[r] = (lo .+ hi) ./ 2
    end
    x .- minimum(x .- w ./ 2) .+ 60
end

function _graph_text(ids, nodes, details, links)
    map(eachindex(ids)) do i
        from = [string(nodes[a].label) for (a, b) in links if b == i]
        string(nodes[i].label) * (isempty(details[i]) ? "" : ": " * details[i]) *
            (isempty(from) ? "" : "  <- " * join(from, ", "))
    end |> lines -> join(lines, "\n")
end

"""
    visualize_model(model; kwargs...) -> Diagram

Draw the structure of a model without running it. Packages add methods for their own models.
"""
function visualize_model end

function Base.show(io::IO, ::MIME"text/plain", d::Diagram)
    print(io, "Diagram, ", d.width, " x ", d.height)
    isempty(d.title) || print(io, ": ", d.title)
    isempty(d.description) || print(io, "\n", d.description)
end
