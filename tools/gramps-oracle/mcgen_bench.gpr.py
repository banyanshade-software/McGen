# Outil Gramps en ligne de commande utilisé par Fixtures/make-bench.sh : il exécute avec Gramps
# la suite d'actions de Fixtures/bench/actions.json, pour comparer la base obtenue à celle que
# produit McGen pour les mêmes actions. Il modifie la base ouverte (une copie).
register(
    TOOL,
    id="mcgen_bench",
    name="McGen bench",
    description="Exécute les actions du banc de compatibilité de McGen",
    version="1.0",
    gramps_target_version="6.0",
    status=STABLE,
    fname="mcgen_bench.py",
    authors=["McGen"],
    authors_email=[""],
    category=TOOL_UTILS,
    toolclass="McGenBench",
    optionclass="McGenBenchOptions",
    tool_modes=[TOOL_MODE_CLI],
)
