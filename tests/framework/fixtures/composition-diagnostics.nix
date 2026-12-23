{
  lib,
  composition,
}: {
  collision =
    (composition.namedDisjoint {
      label = "ownership-fixture";
      layers = [
        {
          name = "first";
          attrs.key = throw "unforced value";
        }
        {
          name = "second";
          attrs.key = 2;
        }
      ];
    }).merged;
}
