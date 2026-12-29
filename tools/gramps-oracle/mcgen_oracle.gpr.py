# Outil Gramps en ligne de commande utilisé par Fixtures/make-expected.sh :
# il écrit en JSON les textes que Gramps affiche (dates, noms, lieux) pour servir
# de référence aux tests de McGen. Il ne modifie pas la base.
register(
    TOOL,
    id="mcgen_oracle",
    name="McGen oracle",
    description="Exporte les affichages de référence de Gramps pour les tests de McGen",
    version="1.0",
    gramps_target_version="6.0",
    status=STABLE,
    fname="mcgen_oracle.py",
    authors=["McGen"],
    authors_email=[""],
    category=TOOL_UTILS,
    toolclass="McGenOracle",
    optionclass="McGenOracleOptions",
    tool_modes=[TOOL_MODE_CLI],
)
