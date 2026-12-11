(
{ |name, filename|
  var desc = SynthDescLib.global.at(name.asSymbol);
  var def = desc.tryPerform(\def);
  if(def.isNil) { "missing" } {
    File.use(filename, "w", { |file|
      var stageMap = def.metadata.tryPerform(\at, \mxStageMap);
      var controlNodes = def.children.select { |ugen| ugen.class.isControlUGen };
      var controls = desc.controls.reject { |control| control.name == '?' }.collect { |control|
        var node = controlNodes.detect { |ugen|
          (control.index >= ugen.specialIndex) and: { control.index < (ugen.specialIndex + ugen.numOutputs) }
        };
        [control.name.asString, control.index, control.rate.asString, control.defaultValue.asArray.collect(_.asString),
          if(node.isNil) { -1 } { node.synthIndex }, if(node.isNil) { -1 } { control.index - node.specialIndex }]
      };
      file.write(controls.asCompileString ++ "\n");
      def.children.do { |ugen|
        var origin = stageMap.tryPerform(\at, ugen.synthIndex) ? #["", ""];
        var op = ugen.tryPerform(\operator);
        var inputs = (ugen.inputs ? #[]).collect { |input, i|
          var argIndex = if(ugen.isKindOf(AbstractOut)) { i.min(ugen.class.numFixedArgs) } { i };
          var portName = ugen.argNameForInputAt(argIndex);
          var source = if(input.isNumber) { input.asString } { [input.synthIndex, input.outputIndex] };
          [(portName ? "").asString, source]
        };
        file.write([ugen.synthIndex, ugen.class.name.asString, (op ? "").asString,
          ugen.rate.asString, ugen.numOutputs, inputs, origin[0].asString, origin[1].asString].asCompileString ++ "\n");
      };
    });
    "ok"
  }
}
)
