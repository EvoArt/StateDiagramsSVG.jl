using Test
using StateDiagramsSVG
import CairoMakie

@testset "README example" begin
    source = read(joinpath(@__DIR__, "..", "README.md"), String)
    blocks = [m.captures[1] for m in eachmatch(r"```julia\s*\n(.*?)```"s, source)]
    examples = filter(block -> occursin("d = state_diagram", block), blocks)
    @test length(examples) == 1
    mktempdir() do folder
        cd(folder) do
            diagram = Base.include_string(Main, only(examples), "README.md example")
            @test diagram isa Diagram
            @test isfile("workflow.svg")
            @test isfile("workflow.tex")
            @test isfile("workflow.typ")
            @test occursin("<svg", read("workflow.svg", String))
            @test occursin("\\begin{tikzpicture}", read("workflow.tex", String))
            @test occursin("cetz.canvas", read("workflow.typ", String))
        end
    end
end

@testset "model language" begin
    d = state_diagram(raw"""
        state A: Active
        state B: Paused
        state C: Complete
        A -> B: wait | p_AB ~ $p_{AB}$
        A, B -> C: finish | 1-p ~ $1-p$
        section RATE [wide]: mean rate | per interval
        """; title="Example")
    @test occursin("Active", svg(d))
    @test occursin("finish from any live state", svg(d))
    @test occursin(raw"$p_{AB}$", tikz(d))
    @test !occursin(raw"$p_{AB}$", svg(d))
    @test occursin("cetz.canvas", cetz(d; standalone=true))
    @test_throws ArgumentError state_diagram("state A: Active\nA -> X: stop | p")
end

@testset "states in any order" begin
    states = [:S => "Susceptible", :E => "Exposed", :D => "Dead", :I => "Infectious"]
    moves = [(from=:S, to=:E, label="infection", detail="coupled"), (from=:E, to=:I, label="progression"),
             (from=:S, to=:I, label="fast"), (from=:I, to=:S, label="recovery", dashed=true),
             (from=:I, to=:I, label="stay"), (from=:S, to=:D, label="death"), (from=:I, to=:D, label="death")]
    long = "    rate = " * join(["term$k" for k in 1:40], " + ")
    d = flow_diagram(states, moves; cards=[(title="infection", lines=["β ~ prior"], formula=["g = 1", long]),
                                           (title="other", lines=["γ ~ prior"])])
    @test d.width >= 1140 && occursin("β ~ prior", svg(d)) && occursin("term40", svg(d)) && occursin("γ ~ prior", svg(d))
    @test StateDiagramsSVG._wrap("  aa bb", 80) == ["  aa bb"]
    @test all(l -> length(l) <= 60, StateDiagramsSVG._wrap(long, 60)) && !endswith(svg(d), "…")
    @test join(strip.(StateDiagramsSVG._wrap(long, 60)), " ") == strip(long)
    # a card's TeX form needs a `$`
    L = StateDiagramsSVG._card_label
    @test L("β ~ Exponential(1)") == ("β ~ Exponential(1)", nothing)
    @test L(raw"λ α ~ $\lambda\alpha$") == ("λ α", raw"$\lambda\alpha$")
    @test L(raw"β ~ Exp(1) ~ $\beta \sim$ Exp, $a ~ b$") == ("β ~ Exp(1)", raw"$\beta \sim$ Exp, $a ~ b$")
    d = flow_diagram(states, moves; cards=[(title="infection", formula=[raw"λ α ~ $\lambda\alpha$"], lines=["β ~ prior"])])
    @test occursin(raw"{$\lambda\alpha$}", tikz(d)) && occursin("λ α", svg(d)) && !occursin("lambda", svg(d))
    @test occursin("setmainfont{Arial}", tikz(d; standalone=true, font="Arial"))
    # on arcs and the shared arrow, where label and detail share a line
    m = [(from=:S, to=:E, label="infection"), (from=:E, to=:S, label="back_1", detail=raw"1/m ~ $1/m$"),
         (from=:S, to=:D, label="death", detail=raw"1 - s ~ $1-s$"), (from=:E, to=:D, label="death", detail=raw"1 - s ~ $1-s$")]
    d = flow_diagram([:S => "S", :E => "E", :D => "D"], m; sink=:D)
    @test occursin(raw"back\_1 $1/m$}", tikz(d)) && occursin(raw"death: $1-s$}", tikz(d))
    @test occursin(">back_1 1/m<", svg(d)) && occursin(">death: 1 - s<", svg(d))
    @test_throws ArgumentError save_typeset("x.gif", d)
    if Sys.which("xelatex") !== nothing && Sys.which("pdftocairo") !== nothing
        mktempdir() do dir
            for f in ("d.pdf", "d.svg", "d.png")
                @test filesize(save_typeset(joinpath(dir, f), flow_diagram(states, moves))) > 1000
            end
            broken = flow_diagram(states, moves; cards=[(title="x", lines=[raw"a ~ $\nosuchmacro$"])])
            @test_throws ErrorException save_typeset(joinpath(dir, "b.pdf"), broken)
        end
    end
    d = flow_diagram(states, moves; sink=:D, title="SEID", cards=[(title="infection", lines=["β < 1"])])
    s = svg(d)
    for word in ("Susceptible", "progression", "recovery", "fast", "stay", "β &lt; 1")
        @test occursin(word, s)
    end
    @test count("death", split(s, "</desc>")[2]) == 1        # one line for all of them
    @test occursin("I -> S: recovery", sprint(show, MIME("text/plain"), d))
    @test occursin("tikzpicture", tikz(d)) && occursin("cetz.canvas", cetz(d))
    @test_throws ArgumentError flow_diagram(states, [(from=:S, to=:X, label="")])
    @test_throws ArgumentError flow_diagram(states, moves; sink=:X)

    # arcs that overlap are at different heights
    levels, n = StateDiagramsSVG._levels([(1, 3), (1, 4), (4, 6)], identity)
    @test n == 2 && levels[1] != levels[2]

    # the text language takes them too
    loop = state_diagram("state S: Sus\nstate I: Inf\nS -> I: inf | p\nI -> S: rec | q\nsection A: x | y")
    @test occursin("rec q", svg(loop))
    many = state_diagram(join(["state A$i: a" for i in 1:7], "\n") * "\nA1 -> A2: go | p")
    @test occursin("A7", svg(many))
end

@testset "graph of nodes" begin
    nodes = [(id=:mu, label="μ", detail="Normal(0, 1)"), (id=:s, label="σ"), (id=:x, label="x", kind=:data),
             (id=:z, label="z", kind=:latent), (id=:y, label="y", kind=:observed), (id=:t, label="t", kind=:term)]
    d = graph_diagram(nodes, [:mu => :z, :s => :z, :z => :y, :x => :y, :s => :y, :s => :t])
    @test occursin("y  <- z, x, σ", d.description)
    @test occursin("Normal(0, 1)", svg(d))
    @test occursin("tikzpicture", tikz(d)) && occursin("cetz.canvas", cetz(d))
    @test_throws ArgumentError graph_diagram(nodes, [:mu => :z, :z => :mu])
    @test_throws ArgumentError graph_diagram(nodes, [:mu => :q])
    @test_throws ArgumentError graph_diagram([(id=:a, label="a", kind=:odd)], [])

    # rows: below every parent, no more than `per_row`, no overlaps
    links = [(i, 21) for i in 1:20]
    layer = StateDiagramsSVG._split_rows(StateDiagramsSVG._layers(21, links), links, 6)
    @test all(layer[a] < layer[b] for (a, b) in links)
    @test maximum(count(==(r), layer) for r in layer) <= 6
    rows, w = [[1, 2, 3], [4]], fill(100.0, 4)
    x = StateDiagramsSVG._place(rows, w, [(1, 4), (2, 4), (3, 4)])
    @test x[2] - x[1] >= 124 && x[3] - x[2] >= 124
    @test x[4] ≈ x[2]
end

@testset "Makie extension" begin
    d = Diagram(180, 100)
    rect!(d, 10, 10, 50, 40; radius = 8, fill = "#eef7f9", stroke = "#2879a0")
    arrow!(d, 65, 30, 110, 30)
    text!(d, 120, 30, "end")
    fig, ax = makiefigure(d)
    @test fig isa CairoMakie.Figure
    @test ax isa CairoMakie.Axis
    mktempdir() do folder
        filename = joinpath(folder, "makie.svg")
        CairoMakie.save(filename, fig)
        @test occursin("<svg", read(filename, String))
    end
end

@testset "shared geometry and escaping" begin
    d = Diagram(100, 80; title = "A & B")
    rect!(d, 4, 4, 25, 20; radius = 5, fill = "#abc", stroke = "black")
    circle!(d, 60, 20, 8; fill = "none", stroke = "#123456")
    path!(d, "M 5 60 Q 30 30 55 60 L 75 60 Z";
          fill = "#abcdef", stroke = "#123456")
    text!(d, 10, 35, "A < B & C"; anchor = :end)
    @test occursin("A &amp; B", svg(d))
    @test occursin("A &lt; B &amp; C", svg(d))
    tk = tikz(d)
    cz = cetz(d)
    @test occursin("rounded corners=5.0pt", tk)
    @test occursin("-- cycle", tk)
    @test occursin("radius: 5.0", cz)
    @test occursin("close: true", cz)
    @test_throws ArgumentError tikz(begin
        bad = Diagram(30, 30)
        path!(bad, "M 0 0 A 10 10 0 0 1 20 20")
        bad
    end)
    @test_throws ArgumentError arrow!(d, 0, 0, 1, 1)
end
