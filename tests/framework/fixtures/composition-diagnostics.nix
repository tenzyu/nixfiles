{lib, composition}: {
  pipeline = (composition.namedPipeline {
    label = "projection-fixture";
    steps = [
      {name = "prepare"; run = x: x;}
      {name = "reject"; run = _: throw "fixture rejection";}
    ];
  }).run 0;
  collision = (composition.namedDisjoint {
    label = "ownership-fixture";
    layers = [
      {name = "first"; attrs.key = throw "unforced value";}
      {name = "second"; attrs.key = 2;}
    ];
  }).merged;
  typo = composition.overrideExisting {
    label = "replacement-fixture";
    base = {name = "original";};
    replacements = {naem = "invalid";};
  };
}
