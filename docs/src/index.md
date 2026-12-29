# StateDiagramsSVG.jl

StateDiagramsSVG lays out a diagram from state and transition statements, then
renders SVG, TikZ, CeTZ, or a Makie figure. The core renderer has no dependencies.

Install it with:

```julia
using Pkg
Pkg.add("StateDiagramsSVG")
```

## First diagram

The following example is executed during the documentation build.

```@example workflow
using StateDiagramsSVG

d = state_diagram(raw"""
    state D: Draft
    state R: Review
    state P: Published
    D -> R: submit | p_submit ~ $p_{\mathrm{submit}}$
    R -> P: approve | p_accept ~ $p_{\mathrm{accept}}$
    """; title = "Document workflow", width = 900)

save_svg("workflow.svg", d)
nothing
```

![Document workflow](assets/workflow.svg)

## States in any order, and graphs

A diagram that loops back or skips a state is drawn by [`flow_diagram`](@ref), which
can also be called with vectors:

```@example flow
using StateDiagramsSVG

flow_diagram([:S => "Susceptible", :I => "Infectious", :R => "Recovered"],
             [(from=:S, to=:I, label="infection"), (from=:I, to=:R, label="recovery"),
              (from=:R, to=:S, label="waning")])
```

`cards` go below the states, and can hold a formula:

```@example flow
flow_diagram([:S => "Susceptible", :I => "Infectious"],
             [(from=:S, to=:I, label="infection"), (from=:I, to=:S, label="recovery")];
             cards=[(title="infection", formula=["1 - exp(-β * n_inf[t])"], lines=["β ~ Exponential(1)"]),
                    (title="recovery", formula=["1 - exp(-1 / τ)"], lines=["τ ~ Gamma(2, 5)"])])
```

[`graph_diagram`](@ref) draws a directed graph:

```@example flow
graph_diagram([(id=:mu, label="μ", detail="Normal(0, 1)"), (id=:x, label="x", kind=:data),
               (id=:y, label="y", detail="Normal(μ + x, 1)", kind=:observed)],
              [:mu => :y, :x => :y])
```

## Panels and labels

Add an `entry:` or `note:` line for context. Use
`section NAME [wide]: text | detail` for an explanatory panel. A label can have
a TeX alternative after ` ~ `, which the TikZ backend uses verbatim. See
[Backends](@ref) for vector TeX output and Makie, and [API](@ref) for the
underlying drawing functions.
