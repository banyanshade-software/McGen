# Outil Gramps en ligne de commande utilisé par Fixtures/make-templates.sh : il écrit, pour
# chaque classe de gramps.gen.lib, l'ordre des clés de son JSON et un objet vide, pour que
# McGen crée et enregistre des objets exactement comme Gramps. Il ne modifie pas la base.
register(
    TOOL,
    id="mcgen_templates",
    name="McGen templates",
    description="Exporte les modèles JSON des classes Gramps pour McGen",
    version="1.0",
    gramps_target_version="6.0",
    status=STABLE,
    fname="mcgen_templates.py",
    authors=["McGen"],
    authors_email=[""],
    category=TOOL_UTILS,
    toolclass="McGenTemplates",
    optionclass="McGenTemplatesOptions",
    tool_modes=[TOOL_MODE_CLI],
)
