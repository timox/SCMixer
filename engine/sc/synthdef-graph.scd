(
{ |name, filename|
  var def = SynthDescLib.global.at(name.asSymbol).tryPerform(\def);
  if(def.isNil) { "missing" } {
    File.use(filename, "w", { |file|
      def.children.do { |ugen|
        var op = ugen.tryPerform(\operator);
        var label = ugen.class.name.asString;
        var inputs = (ugen.inputs ? #[]).collect { |input|
          if(input.isNumber) {
            input.asString
          } {
            [input.synthIndex, input.outputIndex]
          }
        };
        if(op.notNil) { label = label ++ " (" ++ op.asString ++ ")" };
        file.write([label, ugen.rate.asString, inputs].asCompileString);
        file.write("\n");
      };
    });
    "ok"
  }
}
)
