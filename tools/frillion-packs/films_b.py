# Continues films_a.py.
FILMS = []
def F(title, year, clues, hints, aliases=(), series=None):
    FILMS.append(dict(title=title, year=year, clues=clues, hints=hints, aliases=list(aliases), series=series))

F("Barbie", 2023, [
 "A perfect life develops a flaw one morning, and it starts with feet that touch the floor.",
 "She leaves home to find the person whose sadness is leaking into her, and brings an uninvited passenger.",
 "He discovers horses and patriarchy, and takes both back with him.",
 "{D} directed it in {Y}, sharing its opening weekend with a film about a bomb.",
 "{A1} has the title role; {A2} is Just Ken."],
 ["The trip uses a boat, a rocket and roller skates.", "The company boardroom is full of men.", "It opens with a joke about apes and a monolith.", "His job is beach.", "Everything at home is pink."])
F("Dune", 2021, [
 "A family is given the richest posting in the empire, and the father already suspects it's a trap.",
 "His son has been dreaming of a girl in a place he has never visited.",
 "Everyone wants the spice, nobody walks in rhythm, and something enormous listens under the sand.",
 "{D} filmed the first half of Frank Herbert's novel for {Y}.",
 "{A1} is Paul Atreides, with {A2} as his mother."],
 ["A box tests how much pain he can bear.", "The aircraft beat their wings like dragonflies.", "The suits recycle sweat.", "The planet is Arrakis.", "The desert people are the Fremen."], aliases=["Dune Part One"], series="Dune")
F("Spider-Man: Into the Spider-Verse", 2018, [
 "A teenager who'd rather be painting walls gets a new school, a strange bite and no idea what to do next.",
 "Help arrives from several versions of the same hero, one of them badly out of shape.",
 "A machine under Brooklyn is tearing worlds together, and one of the visitors is a cartoon pig.",
 "It won the {Y} Oscar for animated feature by looking like a printed comic in motion.",
 "{A1} voices Miles Morales."],
 ["His father is a police officer.", "His uncle takes him underground to paint.", "One ally is in black and white.", "The advice is to take a leap of faith.", "The villain is Kingpin."], aliases=["Into the Spider-Verse"], series="Spider-Man")
F("Black Panther", 2018, [
 "A new king has barely been crowned when a stranger arrives with a real claim and a real grievance.",
 "His little sister runs the laboratory, and his bodyguards are the best fighters in the country.",
 "The nation has been hiding its wealth, its trains and its rare metal behind a hologram.",
 "{D} directed this {Y} Marvel film, the first of them nominated for Best Picture.",
 "{A1} is T'Challa; {A2} is Killmonger."],
 ["A flower gives the ruler strength.", "A museum loses an axe.", "The challenge is fought above a waterfall.", "The metal is vibranium.", "The country is Wakanda."], series="Marvel")
F("Iron Man", 2008, [
 "A weapons salesman is badly hurt by his own product and handed a very small workshop.",
 "He comes home, eats a cheeseburger and cancels the family business on live television.",
 "His second version flies, gleams red and gold, and has trouble with ice.",
 "{D}'s {Y} film began the highest-earning franchise in cinema.",
 "{A1} is Tony Stark, with {A3} as Obadiah Stane."],
 ["It begins with a convoy in Afghanistan.", "His helper is a computer with good manners.", "A light in his chest keeps him alive.", "His father's old partner can't be trusted.", "He doesn't keep the secret."], series="Marvel")
F("Knives Out", 2019, [
 "A bestselling writer turns eighty-five, tells his family some hard truths, and doesn't see the morning.",
 "The only person who can't lie without being sick knows exactly what happened.",
 "A detective with a honeyed accent talks about a doughnut hole inside a doughnut's hole.",
 "{D} wrote and directed this {Y} whodunnit.",
 "{A1} is Benoit Blanc, opposite {A3} as the nurse Marta."],
 ["The house has a trick window.", "The will is a shock.", "One relative famously wears a cable-knit sweater.", "A mug has the last word.", "The dogs notice more than the family."], series="Knives Out")
F("The Truman Show", 1998, [
 "A cheerful man wants to visit Fiji, and everyone in his pleasant town has a reason he shouldn't.",
 "A studio light falls out of a clear sky, and a man in the street looks like his late father.",
 "His wife holds products up when she talks, because millions of people are watching.",
 "{D} directed it in {Y}, before reality television took over.",
 "{A1} plays the only person who doesn't know."],
 ["He's afraid of water.", "He says good afternoon, good evening and good night in advance.", "The traffic goes round in circles.", "The moon is a control room.", "The town is called Seahaven."])
F("Groundhog Day", 1993, [
 "A man who thinks he's too good for a small town is given a great deal of time to reconsider.",
 "He learns piano, ice sculpture and French, all without anyone seeing him practise.",
 "The same song wakes him at six, and the same puddle is waiting on the corner.",
 "{D} directed and co-wrote this {Y} comedy.",
 "{A1} is the weatherman Phil, and {A2} is his producer Rita."],
 ["A blizzard closes the road.", "Ned sells insurance.", "The clock radio plays Sonny and Cher.", "The place is Punxsutawney.", "A small animal predicts the weather."])
F("Jaws", 1975, [
 "The police chief wants the beaches closed; the mayor would like to discuss the summer trade.",
 "Three men who barely get along head out together: a sheriff, a scientist and a hunter.",
 "Two notes on a tuba, some yellow barrels, and a boat that turns out to be too small.",
 "{D} was in his twenties when it became {Y}'s phenomenon.",
 "{A1} is Chief Brody; {A3} is Hooper."],
 ["The chief hates the water.", "The town is Amity Island.", "They compare scars at night.", "The mechanical star kept breaking down.", "The hunter is called Quint."])
F("Alien", 1979, [
 "A tired crew is woken early to answer a signal, and one of them comes back with something on his face.",
 "Dinner goes horribly wrong, and one colleague has instructions the others don't know about.",
 "It bleeds acid, it moves through the ducts, and it keeps growing.",
 "{D} made it in {Y}, with a creature designed by H. R. Giger.",
 "{A2} plays Ripley, warrant officer of the Nostromo."],
 ["The ship's computer is called Mother.", "The cat is Jones.", "They're hauling ore back to Earth.", "A motion tracker makes things worse.", "The poster warned that no one can hear you scream."], series="Alien")
F("E.T. the Extra-Terrestrial", 1982, [
 "A lonely boy from a broken home leaves a trail of sweets, and someone very far from home follows it.",
 "He and his brother and sister hide the visitor in a wardrobe among the soft toys.",
 "A glowing finger, an idea borrowed from a comic strip, and a bicycle crossing the moon.",
 "{D} made it in {Y}, between two adventures with a whip and a hat.",
 "{A1} plays Elliott, with a very young Drew Barrymore as Gertie."],
 ["The boy feels what his friend feels.", "Frogs are set free at school.", "Men with keys are searching the woods.", "A potted flower shows how he's doing.", "He'd like to phone home."], aliases=["ET", "E.T."])
F("The Godfather", 1972, [
 "The youngest son in uniform tells his girlfriend that the family business isn't his.",
 "Then his father is shot buying oranges, and someone has to sit down with the men responsible.",
 "It opens with favours at a wedding and closes with a door.",
 "{D} adapted Mario Puzo's novel in {Y}.",
 "{A1} is Vito Corleone; {A2} is Michael."],
 ["A film producer wakes to a horrible surprise.", "A gun is hidden behind a cistern.", "Part of it takes place in Sicily.", "The offer can't be refused.", "The advice is to leave the gun and take the cannoli."], series="The Godfather")
F("Home Alone", 1990, [
 "A family of fifteen oversleeps, counts heads badly and makes its flight with one mistake.",
 "The mistake is eight years old and, for a day or two, delighted.",
 "Two burglars meet paint tins, a hot doorknob and a great many toy cars.",
 "John Hughes wrote it and {D} directed it, for Christmas {Y}.",
 "{A1} plays Kevin, slapping on aftershave."],
 ["He wishes they would disappear.", "The neighbour with the shovel is misunderstood.", "A gangster film scares off a delivery boy.", "The family has gone to Paris.", "The thieves call themselves the Wet Bandits."], series="Home Alone")
F("Cast Away", 2000, [
 "A man who lives by the clock loses his schedule, his comforts and four years.",
 "Before he left, he gave his girlfriend a ring box and said he'd be right back.",
 "He opens parcels, makes fire, pulls his own tooth, and confides in a volleyball.",
 "{D} stopped filming for a year so his star could lose the weight, then released it in {Y}.",
 "{A1} plays Chuck, a FedEx engineer."],
 ["One parcel stays unopened.", "It has long stretches with no music.", "Ice skates are useful for dentistry.", "A piece of plastic becomes a sail.", "His friend's name is Wilson."])
F("The Sixth Sense", 1999, [
 "A child psychologist wants to make up for the patient he failed, by helping a boy with the same fear.",
 "At home his wife barely speaks to him, and the boy's mother finds every kitchen cupboard open.",
 "The breath turns to mist, and the boy whispers what he sees.",
 "{D} wrote and directed it, and audiences in {Y} promised not to tell.",
 "{A1} is the doctor and {A2} is Cole."],
 ["The colour red is worth watching.", "It's set in Philadelphia.", "A videotape is played at a funeral.", "He hides in a tent in his bedroom.", "They don't know that they're dead."])
F("Ratatouille", 2007, [
 "A gifted cook has the nose, the palate and the ambition, and is legally a health hazard.",
 "He forms a partnership with a clumsy kitchen boy who can't boil an egg.",
 "The controls are tufts of hair under a chef's hat, and a feared critic has booked a table.",
 "{D} directed this {Y} Pixar film.",
 "Remy, voiced by {A1}, lives by the motto that anyone can cook."],
 ["He was struck by lightning with a mushroom.", "The restaurant was Gusteau's.", "The critic's office is shaped like a coffin.", "The head chef sells frozen dinners.", "The setting is Paris."])
F("Catch Me If You Can", 2002, [
 "After his parents split, a teenager finds out that a uniform answers most questions.",
 "He is a pilot, then a doctor, then a lawyer, and he spends each Christmas Eve on the telephone.",
 "The man at the other end is the agent chasing him, and a printer in France ties it all together.",
 "{D} made it in {Y}, with a jazzy score by John Williams.",
 "{A1} is Frank Abagnale; {A2} is Carl Hanratty."],
 ["He pretends to be the substitute teacher.", "He soaks the logos off toy aeroplanes.", "The crimes involve cheques.", "Knock, knock is the start of the agent's only joke.", "He walks through Miami airport among stewardesses."])
F("The Grand Budapest Hotel", 2014, [
 "A guest leaves a priceless painting to the man who made her stays so pleasant, and her family objects.",
 "He's perfumed, poetic and in prison; his lobby boy has a plan involving pastry boxes.",
 "There's a ski chase, a secret society of concierges and a great deal of pink.",
 "{D} framed each decade in a different screen shape in {Y}.",
 "{A1} is Monsieur Gustave, with {A3} as Zero."],
 ["The painting is Boy with Apple.", "The pastries come from Mendl's.", "The country is the made-up Zubrowka.", "Guests ride up by funicular.", "The scent is L'Air de Panache."])
F("RRR", 2022, [
 "Two men become best friends during a rescue under a burning bridge, each hiding who he really is.",
 "One has sworn to bring home a stolen child; the other has sworn to find the man who's coming for her.",
 "A dance on a lawn humiliates the British, and wild animals arrive by lorry.",
 "{D}'s {Y} Telugu epic won an Oscar for its song Naatu Naatu.",
 "{A1} is Bheem; {A2} is Raju."],
 ["It's set in the 1920s.", "One stands for water, the other for fire.", "One carries the other on his shoulders in a fight.", "The governor's name is Scott.", "The title is one letter, three times."], aliases=["Roudram Ranam Rudhiram", "Rise Roar Revolt"])
F("Baahubali: The Beginning", 2015, [
 "A woman holds a baby above a river with her last strength, and villagers raise him below a waterfall.",
 "He keeps climbing towards whatever is up there, and finds a statue of a man with his face.",
 "It ends on a loyal warrior's confession that had all of India asking why.",
 "{D} made it in {Y} as the first half of a two-part Telugu epic.",
 "{A1} plays father and son; {A2} plays Bhallaladeva."],
 ["He follows a mask that fell from above.", "He lifts a stone shrine onto his shoulder.", "The kingdom is Mahishmati.", "The warrior is Kattappa.", "The enemy tribe has its own invented language."], aliases=["Baahubali", "Bahubali", "Bahubali The Beginning", "Baahubali 1"], series="Baahubali films")
F("Eega", 2012, [
 "A man is murdered by a jealous tycoon, and comes back with one goal and a very short lifespan.",
 "He has no voice, no hands and no weight, but he can stop his killer from sleeping.",
 "He trains with tiny weights and wears goggles, and the woman he loved makes his armour.",
 "{D} made it in {Y}, before his two-part epic about a kingdom.",
 "{A1} plays Sudeep, a businessman tormented by an insect."],
 ["She makes miniature art.", "A cannon is loaded with something small.", "The villain can't trust his own razor.", "It was also filmed in Tamil.", "The title is Telugu for a housefly."], aliases=["Makkhi", "Naan Ee"])
F("3 Idiots", 2009, [
 "Two old friends abandon a flight and a pair of trousers to look for someone who vanished after graduation.",
 "He asked why, ignored marks, and came first in class anyway.",
 "A stolen exam paper, a baby delivered with a vacuum cleaner, and a hand on the heart: all is well.",
 "{D} directed this Hindi comedy, released at Christmas {Y}.",
 "{A1} plays Rancho, with {A2} as Farhan."],
 ["The college head writes with both hands at once.", "A speech is sabotaged with new vocabulary.", "One friend would rather photograph animals.", "The search ends at a school in Ladakh.", "The professor's nickname is Virus."], aliases=["Three Idiots"])
F("Dangal", 2016, [
 "A father who wanted sons to win his medal notices who has been beating up the neighbour's boys.",
 "Short hair, early runs and no spicy food follow, and the whole village laughs.",
 "The daughter goes to the national academy and has to choose whose training to trust.",
 "{D}'s {Y} Hindi hit was even bigger in China than at home.",
 "{A1} gained and lost a great deal of weight to play Mahavir Singh Phogat."],
 ["It's based on a real family.", "The home is in Haryana.", "The final is at the Commonwealth Games.", "He is locked in a room during the last match.", "The sport takes place on a mat."])
F("Lagaan: Once Upon a Time in India", 2001, [
 "A drought-stricken village accepts a ridiculous bet, because the alternative is paying double.",
 "The officer who made it is arrogant; his sister secretly helps the other side.",
 "Farmers, a potter and a fortune-teller have three months to learn a game with a bat.",
 "{D} made it for {Y}, and it was nominated for the foreign-language Oscar.",
 "{A1} plays Bhuvan, captain of the eleven."],
 ["The year is 1893.", "The music is by A. R. Rahman.", "One player's withered hand spins the ball.", "The tax is paid in grain.", "The village is Champaner."], aliases=["Lagaan"])
F("PK", 2014, [
 "A newcomer has his way home stolen within minutes, and is told that only God can help him find it.",
 "So he goes looking, politely, at every temple, church and mosque, and asks for a receipt.",
 "He learns language by holding hands and borrows clothes from dancing cars.",
 "{D} and his star reunited for this {Y} Hindi satire.",
 "{A1} has big ears and barely blinks; {A2} is the reporter Jaggu."],
 ["His lost property hangs on a necklace.", "He never drinks, but everyone thinks he does.", "He calls a mistaken prayer a wrong number.", "He arrives in Rajasthan with nothing on.", "The holy man on television is Tapasvi."], aliases=["P.K.", "Peekay"])
F("Dilwale Dulhania Le Jayenge", 1995, [
 "Two students from London miss the same train in Switzerland and can't stand each other for a while.",
 "Her father has already promised her to a friend's son, back in the fields of Punjab.",
 "The hero won't elope: he moves into the wedding house to win over the whole family.",
 "{D} directed his first film in {Y}, and one Mumbai cinema played it for more than twenty years.",
 "{A2} is Raj and {A1} is Simran."],
 ["A cowbell is a souvenir.", "Her father feeds the pigeons.", "He says big nations have small incidents.", "A mustard field hosts the reunion.", "It's usually known by four initials."], aliases=["DDLJ"])
F("Amélie", 2001, [
 "Someone finds a tin of boyhood treasures behind a bathroom tile and decides to return it.",
 "Pleased with the result, she begins arranging small miracles for others and avoiding her own.",
 "A garden gnome sends postcards, and a photo-booth album leads to a man on a moped.",
 "{D} painted Paris in reds and greens for this {Y} French comedy.",
 "{A1} plays the waitress who likes cracking crème brûlée with a spoon."],
 ["She skims stones on a canal.", "Her neighbour repaints one Renoir every year.", "The greengrocer gets what he deserves.", "The accordion and piano score is by Yann Tiersen.", "The café is the Two Windmills."], aliases=["Le Fabuleux Destin d'Amélie Poulain", "Amelie from Montmartre"])
F("Crouching Tiger, Hidden Dragon", 2000, [
 "A warrior gives away his famous sword so that he can retire, and it's stolen that same night.",
 "The thief is young, brilliant, about to be married off, and not at all sorry.",
 "They run up walls, skim across water and duel on the swaying tops of bamboo.",
 "{D}'s {Y} Mandarin epic won four Oscars.",
 "{A1} and {A2} play Li Mu Bai and Yu Shu Lien, who never say what they feel."],
 ["The blade is called Green Destiny.", "A comb is taken in the desert.", "A whole teahouse is demolished.", "The old enemy is Jade Fox.", "The cello solos are by Yo-Yo Ma."], aliases=["Wo Hu Cang Long"])
F("Train to Busan", 2016, [
 "A fund manager who never has time for his daughter agrees to take her to see her mother.",
 "Someone jumps aboard as the doors close, and by the next station the carriages are at war.",
 "The infected can't work the doors and lose interest in the dark, which is where the tunnels help.",
 "{D} moved from animation to live action with this {Y} South Korean hit.",
 "{A1} is the father and {A2} is his daughter."],
 ["It is the girl's birthday.", "A baseball team is on board.", "One selfish passenger does more harm than the monsters.", "The doors between carriages are glass.", "The soldiers at one stop are no help."], aliases=["Busanhaeng"])
