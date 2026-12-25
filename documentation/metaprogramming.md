# Metaprogramming

Sometimes you want to do one thing for every attribute of a class: save it, show it, check it. In Spite you write that as ordinary code over the class:

```gdscript title=walks_and_templates/monster.spite
var name: String
var health: Integer

func Monster(new_name: String, new_health: Integer) {
    name = new_name
    health = new_health
}

func alive(): Boolean {
    return health > 0
}
```
```gdscript title=walks_and_templates/walks_and_templates.spite entry
var console = Console()

func WalksAndTemplates() {
    Monster.attributes.each(describe)
    var troll = Monster("troll", 10)
    show_health(troll)
    var monsters = List<Monster>()
    monsters.append(troll)
    var ghost = Monster("ghost", 0)
    monsters.append(ghost)
    var living = monsters.filter_alive()
    var total = living.sum_health()
    var living_count = living.count
    console.print("alive", living_count, "with", total, "health")
}

func describe(attribute: AttributeDeclaration) {
    console.print("Monster has", attribute.name, "of class", attribute.class)
}

func show_attribute(attribute: AttributeDeclaration, monster: Monster) {
    console.print(monster.name, attribute.name, monster.attributes[attribute].value)
}
```
```output
Monster has name of class String
Monster has health of class Integer
troll health 10
alive 1 with 10 health
```

Three tools are at work here, or could be:

- **A walk** does something for each part of a class. `Monster.attributes.each(describe)` calls `describe` once for each attribute.
- **A template** is a function whose name says which part it is for. `show_health(troll)` is `show_attribute`, written for `health`. `filter_alive()` and
  `sum_health()` are templates of the standard library.
- **A generic** is a class that is filled with types, such as `List<Integer>`.

There are no macros. All of this happens while compiling: `describe` is compiled twice here, once for each attribute, and nothing is looked up when the
program runs. What a class, a function or an attribute can tell you about itself is in [reflection.md](reflection.md).

## Walking a program's structure

A class has `.attributes` and `.functions`, dictionaries by name in the order in which you wrote them. A walk is `each` on such a list:

| To reach | Write |
|---|---|
| every attribute of a class | `Monster.attributes.each(show)` |
| every class in a folder | `Shop.Tools.nested_classes.each(make)`, with `make(part: Class)` |
| every class of the program | `Class.instances.each(bind)` |
| every value of an enum | `Phase.values.each(run)`, with `run(phase: Phase)` |
| the arguments of a function | `function.arguments.each(describe_taken)` |
| one function, if there is one | `Runner.functions["run_each"]`, a `FunctionDeclaration?` |
| the same function of an object | `runner.functions["run_each"]`, a `Function?` |
| the functions whose names end with `_each` | `Runner.functions.filter(walks_each)` |
| each place where the source makes an object | `Framework.Psd.call_declarations.each(cook)` ([reflection.md](reflection.md#the-calls-written-in-the-source)) |

A call can also be put together argument by argument: `Call(Runner.functions["run_each"], runner)`
([reflection.md](reflection.md#a-call-built-before-it-runs)).

A name in `[]` is written out in the code. If you only know it while the program runs, use a filter over the names there are.

```gdscript title=walked_arguments/runner.spite
var total = 0

func update_each(amount: Integer, label: String) {
    total = total + amount + label.length
}

func render_each(scale: Float) {
    if scale > 1.0 {
        total = total + 1
    }
}

func reset() {
    total = 0
}
```
```gdscript title=walked_arguments/walked_arguments.spite entry
var console = Console()

func WalkedArguments() {
    var phases = Runner.functions.filter(walks_each)
    phases.each(describe)
    var count = Runner.functions.count_name_starts_with("re")
    console.print(count, "functions start with re")
}

func walks_each(function: FunctionDeclaration): Boolean {
    return function.name.ends_with("_each")
}

func describe(function: FunctionDeclaration) {
    console.print(function.name)
    function.arguments.each(describe_taken)
}

func describe_taken(argument: Argument) {
    var fresh = made(argument)
    console.print(" ", argument.index, argument.name, "starts as '{fresh}'")
}

func made(argument: Argument): argument.class {
    return argument.class()
}
```
```output
update_each
  0 amount starts as '0'
  1 label starts as ''
render_each
  0 scale starts as '0'
2 functions start with re
```

A function that a filter leaves out gets no copy of `describe`, so `describe` never has to fit it. A walk over nothing does nothing.

The function you give to `each` takes one parameter. If it needs more, keep that in an attribute.

### Walking a type's members

A `type` has `.attributes` too, one for each member it asks for:

```gdscript title=walk_a_type/walk_a_type.spite entry
type Shown {
    label: Function<String>
    count: Integer
}

var console = Console()

func WalkAType() {
    Shown.attributes.each(show)
    var kind: Type = Shown
    var count = kind.attributes.count
    console.print(kind.name, count)
}

func show(declared: AttributeDeclaration) {
    console.print(declared.name, declared.class)
}
```
```output
label String
count Integer
Shown 2
```

### A walker of another object

The function may belong to another object. One helper class can then serve many:

```gdscript title=walker_of_another_object/printer.spite
var console = Console()

func show_text(attribute: Attribute<String>) {
    console.print(attribute.name, attribute.value)
}
```
```gdscript title=walker_of_another_object/hero.spite
var name = "ada"
var title = "captain"
var level = 3
```
```gdscript title=walker_of_another_object/walker_of_another_object.spite entry
var printer = Printer()

func WalkerOfAnotherObject() {
    var hero = Hero()
    hero.attributes.each(printer.show_text)
}
```
```output
name ada
title captain
```

### A walk over a union value

For a value that is one of several classes, you walk the attributes of the class it has:

```gdscript title=walk_over_a_union_value/circle.spite
var radius = 2
```
```gdscript title=walk_over_a_union_value/square.spite
var side = 3
var corners = 4
```
```gdscript title=walk_over_a_union_value/walk_over_a_union_value.spite entry
union Shape {
    Circle
    Square
}

var console = Console()

func WalkOverAUnionValue() {
    var square = Square()
    var shape: Shape = square
    shape.attributes.each(show_number)
}

func show_number(attribute: Attribute<Integer>) {
    console.print(attribute.name, attribute.value)
}
```
```output
side 3
corners 4
```

### A walk over a value held as a type

The same goes for a value held as a `type`:

```gdscript title=walk_over_a_type_value/button.spite
var name = "button"
var gap = 4
var padding = 2
```
```gdscript title=walk_over_a_type_value/label.spite
var name = "label"
var gap = 7
```
```gdscript title=walk_over_a_type_value/walk_over_a_type_value.spite entry
type Styling {
    gap: Integer
}

var console = Console()

func WalkOverATypeValue() {
    var button = Button()
    show_styled(button)
    var label = Label()
    show_styled(label)
}

func show_styled(value: Styling) {
    value.attributes.each(show_number)
}

func show_number(attribute: Attribute<Integer>) {
    console.print(attribute.name, attribute.value)
}
```
```output
gap 4
padding 2
gap 7
```

A function made this way exists once for each class that can be there.

### A refused walk

The error says what is wrong with the walk. The value may be `null`, the function may take more than one parameter, or a parameter that isn't an
attribute:

```text
shapes.spite:15: error: 'value.attributes.each(show_number)' walks a 'Shapes.Styling?', which may be null, and a walk needs the value whose attributes it lists: prove it present first, with 'fallback' or an 'if' (in Shapes.show_styled)
```

### Asking a question while compiling

What a class says about itself is known while compiling, so an `if` on it keeps only the branch that is taken:

```gdscript title=asking_functions/loader.spite
var loaded = List<String>()

func load_each(path: String, into: List<String>) {
    var file_path: Path? = path
    crash file_path
    var file = File(file_path)
    var text = file.read_as_string()
    fallback text.class == String
    into.append(path)
    loaded.append(text)
}

func tick_each(amount: Integer) {
    loaded.append("tick {amount}")
}
```
```gdscript title=asking_functions/asking_functions.spite entry
var console = Console()

func AskingFunctions() {
    var loading = Loader.functions["load_each"]
    if loading {
        console.print("load_each can wait:", loading.is_resumable)
        console.print("it changes 'into':", loading.arguments[1].is_mutated)
        console.print("it changes 'path':", loading.arguments[0].is_mutated)
    }
    var ticking = Loader.functions["tick_each"]
    if ticking {
        console.print("tick_each can wait:", ticking.is_resumable)
    }
    console.print("a Loader has state:", Loader.is_stateful)
}
```
```output
load_each can wait: true
it changes 'into': true
it changes 'path': false
tick_each can wait: false
a Loader has state: true
```

Some questions that are useful in a walk:

| Question | Answers |
|---|---|
| `attribute.class.satisfies_type(Number)` | whether the attribute is a number |
| `part.has_function("update")` | whether the class has that function |
| `function.is_resumable` | whether the function may wait, for a file or for the network |
| `argument.is_mutated` | whether the function changes what it is given, itself, in what it calls or through a function value (`from.each(into.append)` changes `into`) |
| `function.reads`, `function.writes` | the attributes it reads and writes |
| `function.calls`, `function.called_by` | who calls whom |

```gdscript
func write_number(attribute: AttributeDeclaration) {
    if attribute.class.satisfies_type(Number) {
        columns.append(attribute.name)
    }
}
```

**A `crash` on such a question is a compile error when it fails.** A library uses this to say what it needs, and your build fails at the line that
breaks it:

```gdscript
func run_between_frames(system: $system_type) {
    var update = $system_type.functions["update_each"]
    crash update
    crash not update.arguments[0].is_mutated
}
```

Your program can check itself the same way. With `Class.instances.each(check_a_folder)` where the program starts, this fails the build when a folder of
rules has no `Validator`:

```gdscript
func check_a_folder(folder: Class) {
    fallback folder.name_with_outer_classes.starts_with("Game.Rules.")
    var names = folder.nested_classes.map_names()
    var has_a_validator = names.contains("Validator")
    crash has_a_validator
}
```

A `fallback` on such a question leaves out the rest of the function for the classes it doesn't fit, so the rest may use what only the others have.

In a generic class you ask about the type it was given:

```gdscript title=generic_questions/caller.spite
generic $target_type

func call(target: $target_type): String {
    var run = $target_type.functions["run_each"]
    if run {
        target.run_each(3)
        return "{$target_type.name} runs"
    }
    return "{$target_type.name} has no run_each"
}
```
```gdscript title=generic_questions/walker.spite
var steps = 0

func run_each(amount: Integer) {
    steps = steps + amount
}
```
```gdscript title=generic_questions/rock.spite
var weight = 3
```
```gdscript title=generic_questions/generic_questions.spite entry
var console = Console()

func GenericQuestions() {
    var walker = Walker()
    var walkers = Caller<Walker>()
    var walked = walkers.call(walker)
    console.print(walked, walker.steps)
    var rock = Rock()
    var rocks = Caller<Rock>()
    var rocked = rocks.call(rock)
    console.print(rocked, rock.weight)
}
```
```output
Walker runs 3
Rock has no run_each 3
```

`Caller<Rock>` keeps only its last `return`, so it doesn't matter that a `Rock` has no `run_each`.

## Templates: when the name says what it is given

A walk is for every member. A template is for one, named in the call. You make one by giving a function a parameter whose name is a word of the
function's own name:

```gdscript
func show_attribute(attribute: AttributeDeclaration, label: Label)
```

`attribute` is in the name, so this is `show_text(label)`, `show_copies(label)` and so on. One copy is compiled for each name that you call:

```gdscript title=name_templates/label.spite
var text = "fragile"
var copies = 2

func get_urgent(): Boolean {
    return copies > 1
}
```
```gdscript title=name_templates/name_templates.spite entry
var console = Console()

func NameTemplates() {
    var label = Label()
    show_text(label)
    show_urgent(label)
    double_copies(label)
    show_copies(label)
}

func show_attribute(attribute: AttributeDeclaration, label: Label) {
    console.print(attribute.name, "is", label.attributes[attribute].value)
}

func double_attribute(attribute: AttributeDeclaration, label: Label) {
    label.attributes[attribute].value = label.attributes[attribute].value * 2
}
```
```output
text is fragile
get_urgent is true
copies is 4
```

The parameter's type says what the word can stand for:

| Type | The word stands for |
|---|---|
| `AttributeDeclaration` | an attribute, or a [getter](functions_and_operators.md#a-value-worked-out-from-the-object-is-a-getter), whose `attribute.name` is `get_urgent` for `show_urgent` |
| `FunctionDeclaration` | a function whose name fits a pattern |
| `Argument` | an argument of a function |

Inside, `attribute` describes the member: `attribute.name`, `attribute.class`. `label.attributes[attribute].value` is that attribute of `label`, to read
and to write.

**Which class it is for follows from the body.** It is the class of the value you use the attribute on, `label` here. If you use it on two values, the
template covers the attributes that both have. If you use it on none, the compiler can't know and says so.

Private attributes are included. If a template would make a function that the class already has, that is an error.

### A template for the class itself

`set_attribute` and `get_attribute` answer every write and read of an attribute ([functions_and_operators.md](functions_and_operators.md#settergetter-interception)).
A function written for one name wins over the template. A name that the class doesn't have at all, such as `total_strength`, is answered by a template too if it
fits, here `get_total_attribute`:

```gdscript title=own_accessors/person.spite
var age = 0
var name = ""

func set_attribute(attribute: AttributeDeclaration, value: attribute.class) {
    attributes[attribute].value = value
}

func get_attribute(attribute: AttributeDeclaration): attribute.class {
    return attributes[attribute].value
}

func set_name(new_name: String) {
    attributes["name"].value = new_name.upper_case
}
```
```gdscript title=own_accessors/own_accessors.spite entry
var console = Console()

func OwnAccessors() {
    var person = Person()
    person.name = "ann"
    person.age = 30
    console.print(person.name, person.age)
}
```
```output
ANN 30
```

`attributes[attribute].value` without an object before it is the attribute of the object itself.

### Templates over functions

With a `FunctionDeclaration`, the word is a gap in the names of functions. `run_phase_each` is for all functions named `<phase>_each`:

```gdscript title=function_templates/mover.spite
var steps = 0

func update_each(amount: Integer) {
    steps = steps + amount
}

func render_each(amount: Integer) {
    steps = steps + 10 * amount
}

func reset() {
    steps = 0
}
```
```gdscript title=function_templates/runner.spite
generic $system_type

var console = Console()

var system = $system_type()

func run_all(amount: Integer) {
    run_phases_each(amount)
}

func run_one(amount: Integer) {
    run_render_each(amount)
}

func run_phase_each(phase: FunctionDeclaration, amount: Integer) {
    console.print("running", phase.name, "for", phase.hole, "at place", phase.index)
    system.phase_each(amount)
}
```
```gdscript title=function_templates/function_templates.spite entry
var console = Console()

func FunctionTemplates() {
    var all = Runner<Mover>()
    all.run_all(2)
    console.print(all.system.steps)
    var one = Runner<Mover>()
    one.run_one(2)
    console.print(one.system.steps)
}
```
```output
running update_each for update at place 0
running render_each for render at place 1
22
running render_each for render at place 1
20
```

`run_phases_each` runs it for all that fit, in their order, and `run_render_each` for one. Inside, `system.phase_each(amount)` calls the function in
question, `phase.name` is its name, `phase.hole` what stands in the gap and `phase.index` its place. A name that fits nothing is an error with the names
that would.

`phase.returns` is the class of what it returns, or `Nothing`. An `if` on it is decided for each copy, so functions that return something and functions that don't can
share one template:

```gdscript
if phase.returns == Boolean {
    fallback system.phase()
} else {
    system.phase()
}
```

A walk over a class's functions meets every function that it has, with the getters, setters, `equals`, `copy` and `deep_copy` the compiler writes. `phase.arguments.count`
and `phase.arguments.is_empty` are decided in each copy as well, so `fallback phase.arguments.is_empty` at the top keeps only the functions called without
arguments.

### Templates over arguments

With an `Argument`, you compute the arguments of a call. Call it in the plural, as the arguments:

```gdscript title=argument_templates/mover.spite
var console = Console()

func update_each(amount: Integer, label: String, scale: Float) {
    console.print("update", amount, "'{label}'", scale)
}
```
```gdscript title=argument_templates/filler.spite
generic $system_type

var console = Console()

var system = $system_type()

func run(start: Integer) {
    system.update_each(made_arguments(start))
}

func made_argument(argument: Argument, start: Integer): argument.class {
    console.print("making", argument.index, argument.name, "as", argument.class)
    if argument.class == Integer {
        return start
    }
    return argument.class()
}
```
```gdscript title=argument_templates/argument_templates.spite entry
func ArgumentTemplates() {
    var filler = Filler<Mover>()
    filler.run(7)
}
```
```output
making 0 amount as Integer
making 1 label as String
making 2 scale as Float
update 7 '' 0
```

### Walking a folder or an enum

A walk over a folder calls the function once for each class in it, and inside, `part` is that class. You can use it as a type too, as in
`Column<part>()`:

```gdscript
Shop.Tools.nested_classes.each(make)
Phase.values.each(run)
```

This is how a program finds its own parts, such as all tools of a shop, with no list to keep up to date.

You can hand a folder to a function: `window.register_classes(Theme)`, with `func register_classes(folder: Class) { folder.nested_classes.each(register) }`.

### Member templates

`filter_<member>()`, `sum_<member>()`, `count_<member>()` and the others on a list are templates over the attributes of its items
([collections.md](collections.md)). They are written in Spite, in `common/spite/list.spite`, and you can write your own in the same way:

```gdscript
func average_member(member: AttributeDeclaration): Float? {
    if item_count == 0 {
        return null
    }
    var total: Float = sum_member(member)
    return total / item_count
}
```

The name says what you get back:

| Template | Member | Reads as |
|---|---|---|
| `map_<members>` | plural | the names: `map_names()` |
| `filter_<member>`, `remove_where_<member>` | singular | those that are alive: `filter_alive()` |
| `count_<member>`, `any_<member>`, `all_<member>` | singular | how many, any, all are alive |
| `sum_<member>` | singular | the sum of health: `sum_health()` |
| `find_by_<member>`, `sort_by_<member>` | singular | find by name, sort by health |

- You can leave out the `is_`: `filter_alive()` finds `is_alive`.
- A question can go on after the member: `players.filter_name_starts_with("a")`.
- The plural is the English one: `map_people` for `person`. If Spite gets a word wrong, you can teach it
  ([text.md](../standard_library/documentation/text.md#names-in-another-form)).

In a list of a union, a class can stand where the member would:

```gdscript
var entries = Directory("levels").entries()
crash entries
var files = entries.filter_files()
var sources = entries.filter_path_ends_with(".spite")
var paths = entries.map_paths()
```

`entries` holds `File`s and `Directory`s. `filter_files()` keeps the files, as a `List<File>`.

### Templates and walks, side by side

"Every attribute" is a walk, `Label.attributes.each(describe)`. "This attribute" is a template, `show_copies(label)`. One function can serve both, and it
is compiled once for each member it is used for.

## Generics and codegen values (`$`)

A generic class has gaps that are filled with types. Each has a `generic` line at the top of the file, and its name starts with `$`:

```gdscript title=generics_basics/pair.spite
generic $left_type
generic $right_type

var left: $left_type
var right: $right_type

func Pair(new_left: $left_type, new_right: $right_type) {
    left = new_left
    right = new_right
}

func describe(): String {
    return "{left} and {right}"
}
```
```gdscript title=generics_basics/generics_basics.spite entry
var console = Console()

func GenericsBasics() {
    var scoreboard = Pair<String, Long>("Aria", 42)
    var description = scoreboard.describe()
    console.print(description)
    var inferred = Pair("Hero", 7)
    var inferred_description = inferred.describe()
    console.print(inferred_description)
}
```
```output
Aria and 42
Hero and 7
```

- You give the types in the order of the lines: `Pair<String, Long>("Aria", 42)`.
- You can leave them away when the arguments say them: `Pair("Hero", 7)` is a `Pair<String, Integer>`.
- There are no defaults. Each gap is filled each time.
- Only a class can be generic, and not the entry class of a program. A function that should take several classes takes a
  [`type`](classes_and_files.md), or belongs to a generic class.

```gdscript title=codegen_count_error/codegen_count_error.spite entry error
var console = Console()

func CodegenCountError() {
    var pairs = List<String, Integer>()
    var pairs_count = pairs.count
    console.print(pairs_count)
}
```
```diagnostic
takes 1 codegen value(s), in this order: $element_type
```

After the colon of a `generic` line stands a `type` and nothing else, no class and no enum.

A gap is filled with a type and never with a value:

```gdscript title=codegen_literal_error/codegen_literal_error.spite entry error
var console = Console()

func CodegenLiteralError() {
    var flags = List<true>()
    var flags_count = flags.count
    console.print(flags_count)
}
```
```diagnostic
a codegen value is a type, and 'true' is a value
```

For a value, use an ordinary argument of the constructor. If the value never changes, the compiler makes a version of the class for each value on its
own, so the test on it costs nothing:

```gdscript title=codegen_values_doc/weapon.spite
generic $damage_type

var damage: $damage_type
var is_magic: Boolean

func Weapon(new_damage: $damage_type, magic: Boolean) {
    damage = new_damage
    is_magic = magic
}

func hit(): $damage_type {
    if is_magic {
        return damage * 2
    }
    return damage
}
```
```gdscript title=codegen_values_doc/codegen_values_doc.spite entry
var console = Console()

func CodegenValuesDoc() {
    var staff = Weapon(10, true)
    var club = Weapon(2.5, false)
    var staff_hit = staff.hit()
    var club_hit = club.hit()
    console.print(staff_hit, club_hit)
}
```
```output
20 2.5
```

### Constraining what a generic accepts

After a colon you can name a `type` that has to fit. A class that doesn't is then an error where you name it, and not somewhere inside the generic
class:

```gdscript title=spite/string.spite
func String(from: GenericConstraint.Book): String {
    return "'{from.title}'"
}
```
```gdscript title=generic_constraint/shelf.spite
generic $item_type: Console.Printable

var items = List<$item_type>()

func add(item: $item_type) {
    items.append(item)
}

func describe(): String {
    var first = items.first
    crash first
    return first
}
```
```gdscript title=generic_constraint/book.spite
var title: String

func Book(new_title: String) {
    title = new_title
}
```
```gdscript title=generic_constraint/generic_constraint.spite entry
var console = Console()

func GenericConstraint() {
    load "../spite"
    var books = Shelf<Book>()
    var book = Book("Dune")
    books.add(book)
    var numbers = Shelf<Integer>()
    numbers.add(3)
    var book_text = books.describe()
    var number_text = numbers.describe()
    console.print(book_text, number_text)
}
```
```output
'Dune' 3
```

```gdscript title=generic_constraint_error/generic_constraint_error.spite entry error
var console = Console()

func GenericConstraintError() {
    var sounds = Chorus<Rock>()
    var count = sounds.singers.count
    console.print(count)
}
```
```gdscript title=generic_constraint_error/chorus.spite
generic $singer_type: Singer

type Singer {
    sing: Function<String>
}

var singers = List<$singer_type>()
```
```gdscript title=generic_constraint_error/rock.spite
var weight = 3
```
```diagnostic
'GenericConstraintError.Rock' does not fit type 'Singer', which 'Chorus' requires of $singer_type: it has no function 'sing'
```

This is optional, and it costs nothing while the program runs.

### Asking what a generic was given

`if $value_type == String` asks for a class. `List`, `Dictionary`, `Null` (anything that may be null) and `Enum` ask for a kind. Whether it fits a `type`
is `$value_type.satisfies_type(Named)`.

The answer is known when the class is made, so only the branch that is taken gets compiled. The others may use what this type doesn't have:

```gdscript
func write(value: $value_type): String {
    if $value_type == List {
        return write_list(value)
    }
    return write_number(value)
}
```

What a list or a dictionary holds has a name too: `$value_type.element_type`, `$value_type.key_type`, `$value_type.value_type`:

```gdscript title=describe_kind/kind.spite
generic $kind_type

func name(): String {
    if $kind_type == String {
        return "text"
    } else if $kind_type == Integer {
        return "a whole number"
    } else if $kind_type == Null {
        var inner = Kind<$kind_type.value_type>()
        var inner_name = inner.name()
        return "{inner_name}, or nothing"
    } else if $kind_type == List {
        var element = Kind<$kind_type.element_type>()
        var element_name = element.name()
        return "a list of {element_name}"
    } else {
        return "something else"
    }
}
```
```gdscript title=describe_kind/describe_kind.spite entry
var console = Console()

func DescribeKind() {
    var nested = Kind<List<List<Integer>>>()
    var nested_name = nested.name()
    console.print(nested_name)
    var maybe = Kind<String?>()
    var maybe_name = maybe.name()
    console.print(maybe_name)
    var flag = Kind<Boolean>()
    var flag_name = flag.name()
    console.print(flag_name)
}
```
```output
a list of a list of a whole number
text, or nothing
something else
```

A test for the class of a value works the same way. In a `Detector<Label>`, `item.class == Health` is never true, so its branch goes:

```gdscript title=generic_never_true/detector.spite
generic $item_type

func is_health(item: $item_type): Boolean {
    if item.class == Health {
        return true
    }
    return false
}
```
```gdscript title=generic_never_true/health.spite
var points = 3

func total(): Integer {
    return points
}
```
```gdscript title=generic_never_true/label.spite
var text = "fragile"

func shown(): String {
    return text
}
```
```gdscript title=generic_never_true/generic_never_true.spite entry
var console = Console()

func GenericNeverTrue() {
    var labels = Detector<Label>()
    var healths = Detector<Health>()
    var label = Label()
    var label_answer = labels.is_health(label)
    var health = Health()
    var health_answer = healths.is_health(health)
    console.print(label_answer, health_answer)
}
```
```output
false true
```

`$component_type.name` is the name of the class, and `$component_type.attributes` its attributes:

```gdscript title=codegen_class_name/column.spite
generic $component_type

func label(): String {
    var name = $component_type.name
    return "a column of {name}"
}
```
```gdscript title=codegen_class_name/codegen_class_name.spite entry
var console = Console()

func CodegenClassName() {
    var words = Column<String>()
    var label = words.label()
    console.print(label)
}
```
```output
a column of String
```

## Function wrappers

A wrapper runs around every call of a function, and the function knows nothing about it. A package can use this to count calls, to log them or to send
them over a network:

```gdscript title=function_wrappers_doc/door.spite
var opened = 0

func controlled_by(): Integer {
    return 7
}

func open(amount: Integer): Integer {
    opened = opened + amount
    return opened
}
```
```gdscript title=function_wrappers_doc/logbook.spite
singleton

type Controlled {
    controlled_by: Function<Integer>
}

var console = Console()
var calls = 0

func Logbook() {
    Class.instances.each(wrap_controller)
}

func wrap_controller(controller: Class) {
    fallback controller.has_function("controlled_by")
    controller.functions.each(wrap_public)
}

func wrap_public(function: FunctionDeclaration) {
    fallback function.name != "controlled_by" and function.name != "equals"
    function.wrappers.append(logged)
}

func logged(wrapped: Function, call: Call<Controlled>): wrapped.returns {
    var target = wrapped.instance
    var controller = target.controlled_by()
    console.print("before", wrapped.name, "for", controller)
    calls = calls + 1
    if wrapped.returns == Nothing {
        call.call()
        return
    }
    var answer = call.call()
    console.print("after", wrapped.name, "answered", answer)
    return answer
}
```
```gdscript title=function_wrappers_doc/function_wrappers_doc.spite entry
var console = Console()

func FunctionWrappersDoc() {
    var logbook = Logbook()
    var door = Door()
    var opened = door.open(2)
    console.print(opened, "after", logbook.calls, "call")
    var opening = Door.functions["open"]
    if opening {
        var names = opening.wrappers.map_names()
        var joined = names.join(", ")
        console.print("open is wrapped by", joined)
    }
}
```
```output
before open for 7
before get_opened for 7
after get_opened answered 0
before set_opened for 7
before get_opened for 7
after get_opened answered 2
after open answered 2
2 after 4 call
open is wrapped by logged
```

`opened = opened + amount` reads the attribute through its getter and writes it through its
[setter](functions_and_operators.md#every-attribute-has-a-setter-and-a-getter), and both are functions of the class, so `get_opened` and `set_opened` are there
too. `return opened` reads it once more.

There are no decorators or annotations. A package adds its wrappers with a walk, and a function nobody wraps is compiled as if wrappers didn't exist.

### Adding a wrapper

`function.wrappers.append(wrapper)` adds one. This happens while compiling, so:

- It is written in a `singleton`, and the wrapper is a function of that singleton.
- `function` comes from a walk over a class's `.functions`, or from `Door.functions["open"]`.
- It isn't inside an `if`, a `while` or a `switch`. Choose the functions with a `fallback` before it, as `wrap_public` does.
- The compiler must be able to answer that `fallback`, since it chooses while compiling. `function.name == "open"` and `part.has_function("close")` work, and so
  does a function looked up by a name made from this one, `function.owner_class.functions["allow_{function.name}"]`. For anything else, the error shows these forms.

Only the `wrappers` of a function work like this. A list of yours with that name is an ordinary list.

### The wrapper's signature

```gdscript
func logged(wrapped: Function, call: Call<Controlled>): wrapped.returns
```

- **`wrapped`** is the function. `wrapped.name` is its name, `wrapped.instance` the object it is called on. `wrapped(amount * 2)` goes on with other
  arguments.
- **`call`** is the call. `call.arguments["amount"]` can be read and changed. `call.call()` goes on, and returns what the function returns.
- **`Controlled`** is the class or `type` that this wrapper is for.
- It returns what the function returns. If it returns without going on, the function doesn't run.

### Handing the call on

A wrapper that wants to look at each argument, or change it, hands them on with a [template over arguments](#templates-over-arguments):

```gdscript title=wrapper_spread/seat.spite
var console = Console()

func spark(count: Integer) {
    console.print("spark", count)
}
```
```gdscript title=wrapper_spread/watcher.spite
singleton

var console = Console()

var crossings = 0

func Watcher() {
    Class.instances.each(bind)
}

func bind(part: Class) {
    part.functions.each(wrap)
}

func wrap(function: FunctionDeclaration) {
    fallback function.name == "spark"
    function.wrappers.append(cross)
}

func cross(wrapped: Function, call: Call<Console.Shown>): wrapped.returns {
    crossings = crossings + 1
    wrapped(passed_arguments(call))
}

func passed_argument(argument: Argument, call: Call<Console.Shown>): argument.class {
    console.print("passing", argument.name)
    return call.arguments[argument.name]
}
```
```gdscript title=wrapper_spread/wrapper_spread.spite entry
var console = Console()
var watcher = Watcher()

func WrapperSpread() {
    var seat = Seat()
    seat.spark(3)
    console.print("crossings", watcher.crossings)
}
```
```output
passing count
spark 3
crossings 1
```

`passed_arguments(call)` stands for one call of `passed_argument` for each argument of the wrapped function. For `spark` that is `passed_count(call)`. A function that
takes nothing gets none.

### What a wrapped call does

Every call goes through the wrappers, from wherever it comes. The first one added runs first, and the function itself last.

Setters and getters can be wrapped as well, so a wrapper can hear every write or read of an attribute: `Seat.functions["set_gold"].wrappers.append(guess)`,
`Seat.functions["get_gold"].wrappers.append(counted)`. A constructor can't. A getter or setter that only reads or writes its attribute is used in place unless something wraps it.

## Markup is metaprogramming too

[Markup](markup.md) needs no settings and no language of its own. The compiler turns tags into ordinary statements before anything else, so all of this
page holds for them.

## Tree shaking

Only what a program uses ends up in it, and since all of this is decided while compiling, the compiler knows exactly what that is:

- A template exists for the names that you call, a generic class for the types that you give it, a wrapper for the functions that it wraps.
- Of an `if` on a type or on a setting of the [`Build`](programs.md#compile-time-settings-build), only the branch that is taken is there.
- A walk that is known while compiling leaves no list behind. Lists for reflection while the program runs exist only where it reads them
  ([reflection.md](reflection.md#known-only-at-run-time)).
- A production build has no function that nothing reaches ([optimizations.md](optimizations.md#tree-shaking)).
- What work on several threads needs is only there when the program does such work.

---

Next: [Reflection](reflection.md), the `Spite` classes every class and function is an instance of.
