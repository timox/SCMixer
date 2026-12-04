(
{ |name, filename|
  var desc = SynthDescLib.global.at(name.asSymbol);
  var def = desc.tryPerform(\def);
  if(def.isNil) { "missing" } {
    File.use(filename, "w", { |file|
      var controls = desc.controls.reject { |control| control.name == '?' }.collect { |control|
        [control.name.asString, control.index, control.rate.asString, control.defaultValue.asArray.collect(_.asString)]
      };
      file.write(controls.asCompileString ++ "\n");
      def.children.do { |ugen|
        var op = ugen.tryPerform(\operator);
        var inputs = (ugen.inputs ? #[]).collect { |input, i|
          var argIndex = if(ugen.isKindOf(AbstractOut)) { i.min(ugen.class.numFixedArgs) } { i };
          var portName = ugen.argNameForInputAt(argIndex);
          var source = if(input.isNumber) { input.asString } { [input.synthIndex, input.outputIndex] };
          [(portName ? "").asString, source]
        };
        file.write([ugen.synthIndex, ugen.class.name.asString, (op ? "").asString,
          ugen.rate.asString, ugen.numOutputs, inputs].asCompileString ++ "\n");
      };
    });
    "ok"
  }
}
)
