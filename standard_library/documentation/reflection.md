# `Class`

With reflection, a program looks at its own classes: which attributes a class has, what they hold, which functions there are. Libraries use it to
turn any object into a table, a form or a file.

```gdscript title=pet_form/pet.spite
var name = "Rex"
var age = 3
```
```gdscript title=pet_form/pet_form.spite entry
var console = Console()

func PetForm() {
    Pet.attributes.each(describe)
    var rex = Pet()
    rex.attributes.each(show)
    var barks = Pet.has_function("bark")
    console.print(rex.class, barks)
}

func describe(attribute: AttributeDeclaration) {
    console.print(attribute.index, attribute.name, attribute.class)
}

func show(attribute: Attribute<Console.Printable>) {
    console.print(attribute.name, "is", attribute.value)
}
```
```output
0 name String
1 age Integer
name is Rex
age is 3
Pet false
```

These are the classes you meet there. How to work with them, what is known while compiling and what it costs is in
[reflection.md](../../documentation/reflection.md) of the language, and making code from it in
[metaprogramming.md](../../documentation/metaprogramming.md). You never make one of these objects yourself, except a
[`Call`](#function-functiondeclaration-argument-call).

Nothing in it can be changed, except the value of an attribute. What your program doesn't ask for isn't in it, so reflection you don't use costs
nothing.

You write a class's name to get its `Class`, or ask an object: `Pet` or `rex.class`. `Class.instances` is a list of all classes of the program.

## What it is

| Write | You get |
|---|---|
| `Pet.name` | `Pet` |
| `Pet.name_with_outer_classes` | the name with the folders around it, as `Shop.Tools.Hammer` |
| `Pet.outer_class` | the class of the folder it is in, or `null` at the top |
| `Pet.is_singleton` | whether there is only one object of it |
| `Pet.is_list`, `Pet.is_dictionary`, `Pet.is_enum` | whether it is a `List`, a `Dictionary`, an enum |
| `Pet.is_optional` | whether it is written with a `?` |
| `Pet.is_stateful` | whether one of its functions changes it, or changes a singleton |
| `Pet.generics` | for a class such as `List<Integer>`, what it was given: `numbers.class.generics["element_type"]` is `Integer` |
| `Pet.fingerprint` | a `Long` that stands for the class and stays the same as long as its name does. Save or send it in place of the class |
| `Pet.attributes_fingerprint` | a `Long` that changes when its attributes do, or anything in them. Compare it to know that the other end means [the same thing](../../documentation/reflection.md#a-second-number-changes-with-the-attributes) |

```gdscript title=class_facts/pet.spite
enum Mood {
    'happy'
    'sleepy'
}

var name = "Rex"
var age = 3

func bark(times: Integer): String {
    return "{name} barks {times} times"
}
```
```gdscript title=class_facts/class_facts.spite entry
var console = Console()

func ClassFacts() {
    console.print(Pet.name, Pet.name_with_outer_classes)
    console.print(Pet.is_singleton, Pet.is_list, Pet.is_enum, Pet.is_optional)
    var numbers = [1, 2]
    var element = numbers.class.generics["element_type"]
    console.print(numbers.class.is_list, element)
    console.print(Pet.fingerprint == Pet.attributes_fingerprint)
}
```
```output
Pet ClassFacts.Pet
false false false false
true Integer
false
```

## What is in it

| Write | You get |
|---|---|
| `Pet.attributes` | its attributes by name, as [`AttributeDeclaration`s](#attribute-attributedeclaration), in the order you wrote them. A line that [only binds a singleton](../../documentation/reflection.md#a-line-that-only-binds-a-singleton-is-not-an-attribute) is none |
| `Pet.functions` | its functions by name, as [`FunctionDeclaration`s](#function-functiondeclaration-argument-call) |
| `Pet.enums`, `Pet.unions`, `Pet.types` | the enums, unions and types it declares, by name |
| `Shop.nested_classes` | the classes in its folder |
| `Pet.source_files`, `Shop.source_directories` | the files and the folders it is written in |
| `Pet.call_declarations` | every place where your code makes one, as [`CallDeclaration`s](#calldeclaration-calldeclarationargument) |

An object has `attributes` and `functions` too. There they belong to that object: an attribute has its value, and a function can be called.

```gdscript title=toy_shop/tools/hammer.spite

```
```gdscript title=toy_shop/toy_shop.spite entry
enum Phase {
    'open'
    'closed'
}

var console = Console()

func ToyShop() {
    var nested = ToyShop.nested_classes
    var phases = ToyShop.enums.keys()
    console.print(nested.count, phases)
    console.print(Tools.Hammer.name_with_outer_classes, Tools.Hammer.outer_class)
    var files = Tools.Hammer.source_files
    var folders = ToyShop.source_directories
    console.print(files.count, folders.count)
    console.print(Tools.Hammer.is_dictionary, Tools.Hammer.is_stateful)
}
```
```output
1 [Phase]
ToyShop.Tools.Hammer Tools
1 1
false false
```

## Ask it something

| Write | You get |
|---|---|
| `Pet.satisfies_type(Named)` | whether it fits a `type`. `satisfies_type(Number)` asks whether it is a number |
| `Pet.has_function("bark")` | whether it has that function |
| `Pet.argument_count("bark")` | how many arguments that function takes. **Stops the program** if there is no such function |
| `Pet.function_waits("load")` | whether that function may wait, for a file or the network |
| `a.shares_same_generic_template(b)` | whether both are made from the same class, as `List<Integer>` and `List<String>` are |

In the text for these functions, `<` and `>` stand for any part of a name: `has_function("update_<phase>")` is true for a class with
`update_camera`.

These questions are for classes that the compiler knows when it builds the program. Asked of a `Class` you only get while it runs, `has_function`,
`argument_count` and `function_waits` may **stop the program**.

```gdscript title=asked_class/pet.spite
var name = "Rex"

func bark(times: Integer): String {
    return "{name} barks {times} times"
}
```
```gdscript title=asked_class/asked_class.spite entry
type Named {
    name: String
}

var console = Console()

func AskedClass() {
    var is_named = Pet.satisfies_type(Named)
    var barks = Pet.has_function("bark")
    var count = Pet.argument_count("bark")
    var waits = Pet.function_waits("bark")
    console.print(is_named, barks, count, waits)
    var numbers = [1]
    var texts = ["one"]
    var are_both_lists = numbers.class.shares_same_generic_template(texts.class)
    console.print(are_both_lists)
}
```
```output
true true 1 false
true
```

# `Attribute`, `AttributeDeclaration`

An `AttributeDeclaration` is what a class says about an attribute. An `Attribute<Integer>` belongs to one object and has its value.

| Write | On | You get |
|---|---|---|
| `attribute.name` | both | its name |
| `attribute.class` | both | what it holds |
| `attribute.index` | both | its place in the class, from 0 |
| `attribute.value` | `Attribute` | the value in that object. Set it to change the object |
| `attribute.declaration` | `Attribute` | its `AttributeDeclaration` |
| `attribute.owner_class` | `AttributeDeclaration` | the class it is written in |
| `attribute.source_file()` | `AttributeDeclaration` | the [`File`](files.md) it is written in |

Setting `attribute.value` goes past a `set_` function that the class may have. Inside a function that goes through an object's attributes, `attribute.instance` is that object.

```gdscript title=older_pet/pet.spite
var age = 3
```
```gdscript title=older_pet/older_pet.spite entry
var console = Console()

func OlderPet() {
    var rex = Pet()
    var age = rex.attributes["age"]
    age.value = 4
    console.print(rex.age, age.index, age.class)
    var declared = age.declaration
    var file = declared.source_file()
    console.print(declared.name, declared.owner_class, file.file_name)
}
```
```output
4 0 Integer
age Pet pet.spite
```

# `Function`, `FunctionDeclaration`, `Argument`, `Call`

A `FunctionDeclaration` is what a class says about a function. A `Function` belongs to one object and can be called. A function that you pass
around, such as `rex.bark` without parentheses, is one as well.

| Write on a `Function` | You get |
|---|---|
| `function.name` | its name |
| `function.declaration` | its `FunctionDeclaration` |
| `function.call_function()` | calls it. It **stops the program** if the function takes arguments, and doesn't tell you what it returned |

`function.instance` is the object that it belongs to, for a function that is passed around.

| Write on a `FunctionDeclaration` | You get |
|---|---|
| `declared.name` | its name |
| `declared.arguments` | what it takes, a list of `Argument`s |
| `declared.argument_count()` | how many |
| `declared.returns` | what it returns: a `Class`, a `Union` or a `Type`, and `Nothing` for nothing. That is what `FunctionDeclaration.Returned` means |
| `declared.returned_literal` | the text it returns, for a function that only returns one text written in the code. Any other **stops the program** |
| `declared.is_resumable` | whether it may wait, for a file or the network |
| `declared.reads`, `declared.writes` | the attributes it reads and the ones it changes, also through what it calls |
| `declared.calls`, `declared.called_by` | the functions it calls, and those that call it |
| `declared.wrappers` | the functions [put around it](../../documentation/metaprogramming.md#function-wrappers) |
| `declared.owner_class` | the class it is written in |
| `declared.source_file()`, `declared.source_line` | where it is written |
| `declared.source` | `written` for a function that you wrote. For one that the compiler added, a text that begins with `compiler` |
| `declared.fingerprint` | a `Long` that stands for it, like that of a class |
| `declared.name_fits("update_<phase>")` | whether its name has that form |
| `declared.hole`, `declared.index` | in a [template over functions](../../documentation/metaprogramming.md): the part of the name that changes, and which one it is |

| Write on an `Argument` | You get |
|---|---|
| `argument.name` | its name |
| `argument.class` | what it takes |
| `argument.index` | its place, from 0 |
| `argument.is_mutated` | whether the function changes what it is given |

A `Call` calls a function with arguments that you give by name:

| Write | It does |
|---|---|
| `Call(Pet.functions["feed"], rex)` | prepares the call on that object |
| `call.arguments["amount"] = 3` | gives it an argument |
| `call.call()` | calls it and answers what the function returned |

An argument that is missing or that the function doesn't have is an error while compiling
([reflection.md](../../documentation/reflection.md#a-call-built-before-it-runs)).

```gdscript title=called_by_name/pet.spite
var name = "Rex"
var meals = 0

func feed(amount: Integer): String {
    meals = meals + amount
    return "{name} had {meals}"
}

func sleep() {
    meals = 0
}
```
```gdscript title=called_by_name/called_by_name.spite entry
var console = Console()

func CalledByName() {
    var rex = Pet()
    var feed = Pet.functions["feed"]
    crash feed
    var call = Call(feed, rex)
    call.arguments["amount"] = 3
    var answer = call.call()
    console.print(answer)
    var count = feed.argument_count()
    console.print(feed.name, count, feed.returns, feed.is_resumable, feed.source)
    feed.arguments.each(show)
    var sleep = rex.functions["sleep"]
    crash sleep
    sleep.call_function()
    console.print(sleep.name, sleep.declaration.returns, rex.meals)
}

func show(argument: Argument) {
    console.print(argument.index, argument.name, argument.class, argument.is_mutated)
}
```
```output
Rex had 3
feed 1 String false written
0 amount Integer false
sleep Nothing 0
```

```gdscript title=known_functions/pet.spite
var meals = 0

func feed() {
    meals = meals + 1
}

func feed_twice() {
    feed()
    feed()
}

func get_sound(): String {
    return "woof"
}
```
```gdscript title=known_functions/known_functions.spite entry
var console = Console()

func KnownFunctions() {
    var rex = Pet()
    rex.feed_twice()
    console.print(rex.meals, rex.sound)
    var feed = Pet.functions["feed"]
    crash feed
    console.print(feed.reads.count, feed.writes.count, feed.called_by.count, feed.wrappers.count)
    var twice = Pet.functions["feed_twice"]
    crash twice
    var fits = twice.name_fits("feed_<how>")
    var file = twice.source_file()
    console.print(twice.calls.count, fits, twice.owner_class, file.file_name, twice.source_line)
    var sound = Pet.functions["get_sound"]
    crash sound
    console.print(sound.returned_literal, sound.fingerprint == feed.fingerprint)
}
```
```output
2 woof
1 1 1 0
1 true Pet pet.spite 7
woof false
```

# `CallDeclaration`, `CallDeclaration.Argument`

A place in your code where an object is made. A tool can find every file name that your program will load this way, before it runs.

| Write | You get |
|---|---|
| `call.name` | the name of the class |
| `call.arguments` | what is given there, a list |
| `call.source_file()`, `call.source_line` | where it is written |
| `call.function_declaration` | the constructor it calls |

| Write on one of its arguments | You get |
|---|---|
| `argument.name`, `argument.index` | which argument it is |
| `argument.class` | the class of what is given |
| `argument.is_computed` | whether it is worked out while running, and not simply written there |
| `argument.value` | what is written there, as a text. **Stops the program** if it is computed |

```gdscript title=found_pictures/picture.spite
var name: String

func Picture(file_name: String) {
    name = file_name
}
```
```gdscript title=found_pictures/found_pictures.spite entry
var console = Console()

func FoundPictures() {
    var tree = Picture("tree.png")
    console.print("shown:", tree.name)
    Picture.call_declarations.each(show)
}

func show(call: CallDeclaration) {
    var file = call.source_file()
    console.print(call.name, "in", file.file_name, "line", call.source_line)
    console.print("calls", call.function_declaration.name)
    call.arguments.each(show_argument)
}

func show_argument(argument: CallDeclaration.Argument) {
    console.print(argument.index, argument.name, argument.class, argument.is_computed, argument.value)
}
```
```output
shown: tree.png
Picture in found_pictures.spite line 4
calls Picture
0 file_name String false tree.png
```

# `Enum`, `EnumValue`

`phase.class` of an enum's value is its `Enum`.

| Write | You get |
|---|---|
| `described.name`, `described.name_with_outer_classes` | its name, alone and with the class that declares it |
| `described.owner` | the class that declares it |
| `described.values` | its values by name, as `EnumValue`s |

| Write on an `EnumValue` | You get |
|---|---|
| `value.name` | its name |
| `value.number` | its number |
| `value.index` | its place, from 0 |

To go through the values themselves, write `Phase.values`
([values_and_types.md](../../documentation/values_and_types.md#enums)).

```gdscript title=listed_phases/listed_phases.spite entry
enum Phase {
    'morning'
    'evening'
}

var console = Console()

func ListedPhases() {
    var phase: Phase = 'evening'
    var described = phase.class
    console.print(described.name, described.name_with_outer_classes, described.owner)
    described.values.each(show)
}

func show(value: EnumValue) {
    console.print(value.name, value.number, value.index)
}
```
```output
Phase ListedPhases.Phase ListedPhases
morning 0 0
evening 1 1
```

# `Union`, `Type`

What a class declares with `union` and with `type`.

| Write | On | You get |
|---|---|---|
| `described.name`, `described.name_with_outer_classes` | both | its name, alone and with the class that declares it |
| `described.owner` | both | the class that declares it |
| `described.members` | `Union` | the classes in it, by name |
| `described.satisfies_type(Named)` | `Union` | whether every one of them fits the `type` |
| `described.attributes` | `Type` | what it asks for, by name, as `AttributeDeclaration`s |

```gdscript title=declared_shapes/declared_shapes.spite entry
union Answer {
    String
    Integer
}

type Named {
    name: String
}

var console = Console()

func DeclaredShapes() {
    var answer = DeclaredShapes.unions["Answer"]
    crash answer
    console.print(answer.name, answer.owner, answer.members.count)
    var named = DeclaredShapes.types["Named"]
    crash named
    console.print(named.name, named.owner)
    named.attributes.each(show)
}

func show(attribute: AttributeDeclaration) {
    console.print(attribute.name, attribute.class)
}
```
```output
Answer DeclaredShapes 2
Named DeclaredShapes
name String
```
