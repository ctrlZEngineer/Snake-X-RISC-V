#include <Wire.h>
#include <Adafruit_GFX.h>
#include <Adafruit_SSD1306.h>

// -------- Pins (ESP32-C3 Super Mini) --------
#define VRX_PIN 0   // ADC1_CH0
#define VRY_PIN 1   // ADC1_CH1
#define SW_PIN  3   // Joystick push button (active LOW)

// -------- Grid & Direction Enum (matches Snake_X_RISCV.asm) --------
#define GRID_W    16
#define GRID_H    8
#define MAX_CELLS 128
#define RING_MASK 127

#define DIR_UP    0
#define DIR_RIGHT 1
#define DIR_DOWN  2
#define DIR_LEFT  3

// -------- Calibrated Joystick Thresholds --------
#define LOW_THRESH  1300
#define HIGH_THRESH 3200

Adafruit_SSD1306 display(128, 64, &Wire, -1);

// -------- States --------
enum GameState { STATE_MENU, STATE_PLAY, STATE_OVER };
GameState state = STATE_MENU;

// -------- Menu Options (exact Snake_X_RISCV.asm values) --------
const char* speed_names[3] = {"Slow", "Normal", "Fast"};
const int   speed_vals[3]  = {250, 150, 90}; // ms per step (bada = slow)
const char* level_names[3] = {"Wrap", "Box", "Maze"};

int menu_cursor = 0; // 0=Start, 1=Speed, 2=Level
int speed_idx   = 0; // Default: Slow (250 ms)
int level       = 1; // 1=No Boundary (Wrap), 2=Box, 3=Maze

// -------- Game State --------
uint8_t snake_x[MAX_CELLS];
uint8_t snake_y[MAX_CELLS];
uint8_t occ_grid[MAX_CELLS];

int head_idx  = 2;
int tail_idx  = 0;
int snake_len = 3;
int curr_dir  = DIR_RIGHT;
int score     = 0;
int food_x    = 10, food_y = 4;

unsigned long last_step_ms = 0;
unsigned long last_nav_ms  = 0;
bool last_sw_down = false;

// -------- O(1) Cell Index: (y << 4) | x (zero multiply) --------
static inline int cell_index(int x, int y) {
  return (y << 4) | x;
}

// -------- Auto-detect OLED pins & I2C address --------
bool findOLED(int &outAddr) {
  int pairs[2][2] = {{7, 6}, {6, 7}};
  for (int i = 0; i < 2; i++) {
    int sda = pairs[i][0], scl = pairs[i][1];
    pinMode(sda, INPUT_PULLUP);
    pinMode(scl, INPUT_PULLUP);
    Wire.begin(sda, scl);
    Wire.setClock(100000);
    delay(60);
    for (byte a : {0x3C, 0x3D}) {
      Wire.beginTransmission(a);
      if (Wire.endTransmission() == 0) { outAddr = a; return true; }
    }
    Wire.end();
  }
  return false;
}

// -------- Debounced SW button press (edge trigger) --------
bool sw_just_pressed() {
  bool down = (digitalRead(SW_PIN) == LOW);
  bool pressed = (down && !last_sw_down);
  last_sw_down = down;
  return pressed;
}

// -------- Exact is_barrier() from Snake_X_RISCV.asm --------
bool is_barrier(int x, int y) {
  if (level == 1) return false; // No Boundary (Wrap-around)

  // Outer border walls for Level 2 & Level 3
  if (x == 0 || x == GRID_W - 1 || y == 0 || y == GRID_H - 1) return true;

  if (level == 2) return false; // Box Walls only

  // Level 3 Maze Barriers:
  // Barrier 1: horizontal wall at y = 2, x = 3..6
  if (y == 2 && x >= 3 && x <= 6) return true;
  // Barrier 2: vertical wall at x = 11, y = 3..5
  if (x == 11 && y >= 3 && y <= 5) return true;

  return false;
}

void spawn_food() {
  for (int tries = 0; tries < 256; tries++) {
    int fx = random(0, GRID_W);
    int fy = random(0, GRID_H);
    if (!is_barrier(fx, fy) && occ_grid[cell_index(fx, fy)] == 0) {
      food_x = fx;
      food_y = fy;
      return;
    }
  }
}

void init_game() {
  memset(occ_grid, 0, sizeof(occ_grid));
  // Initial 3 segments: (3,4), (4,4), (5,4)
  snake_x[0] = 3; snake_y[0] = 4; occ_grid[cell_index(3, 4)] = 1;
  snake_x[1] = 4; snake_y[1] = 4; occ_grid[cell_index(4, 4)] = 1;
  snake_x[2] = 5; snake_y[2] = 4; occ_grid[cell_index(5, 4)] = 1;
  tail_idx  = 0;
  head_idx  = 2;
  snake_len = 3;
  curr_dir  = DIR_RIGHT;
  score     = 0;
  spawn_food();
  last_step_ms = millis();
}

void read_joystick_game() {
  int x = analogRead(VRX_PIN);
  int y = analogRead(VRY_PIN);
  int new_dir = curr_dir;

  if (x < LOW_THRESH)       new_dir = DIR_LEFT;
  else if (x > HIGH_THRESH) new_dir = DIR_RIGHT;
  else if (y < LOW_THRESH)  new_dir = DIR_UP;
  else if (y > HIGH_THRESH) new_dir = DIR_DOWN;

  // Reject 180-deg reversal (enum opposite diff = +/-2)
  if (snake_len > 1) {
    int diff = new_dir - curr_dir;
    if (diff == 2 || diff == -2) return;
  }
  curr_dir = new_dir;
}

// Returns true on collision (Game Over)
bool step_frame() {
  int nx = snake_x[head_idx];
  int ny = snake_y[head_idx];

  if (curr_dir == DIR_UP)         ny--;
  else if (curr_dir == DIR_RIGHT) nx++;
  else if (curr_dir == DIR_DOWN)  ny++;
  else                            nx--;

  if (level == 1) {
    // O(1) bitmask wrap-around (matches andi 15 / andi 7)
    nx &= 15;
    ny &= 7;
  } else {
    if (nx < 0 || nx >= GRID_W || ny < 0 || ny >= GRID_H) return true;
  }

  if (is_barrier(nx, ny)) return true;

  bool ate_food = (nx == food_x && ny == food_y);

  // Free vacating tail BEFORE self-collision check
  if (!ate_food) {
    int tx = snake_x[tail_idx];
    int ty = snake_y[tail_idx];
    occ_grid[cell_index(tx, ty)] = 0;
    tail_idx = (tail_idx + 1) & RING_MASK;
  }

  // O(1) self-collision check
  if (occ_grid[cell_index(nx, ny)] != 0) return true;

  // Push new head in O(1)
  head_idx = (head_idx + 1) & RING_MASK;
  snake_x[head_idx] = nx;
  snake_y[head_idx] = ny;
  occ_grid[cell_index(nx, ny)] = 1;

  if (ate_food) {
    score++;
    if (snake_len < MAX_CELLS) snake_len++;
    spawn_food();
  }
  return false;
}

// -------- Rendering --------
void draw_menu() {
  display.clearDisplay();
  display.drawRect(0, 0, 128, 64, SSD1306_WHITE);
  display.setTextColor(SSD1306_WHITE);
  display.setTextSize(1);

  display.setCursor(16, 6);
  display.println("SNAKE X RISC-V");
  display.drawLine(4, 16, 123, 16, SSD1306_WHITE);

  display.setCursor(10, 22);
  display.print(menu_cursor == 0 ? "> " : "  ");
  display.println("Start Game");

  display.setCursor(10, 34);
  display.print(menu_cursor == 1 ? "> " : "  ");
  display.printf("Speed: %s", speed_names[speed_idx]);

  display.setCursor(10, 46);
  display.print(menu_cursor == 2 ? "> " : "  ");
  display.printf("Lvl %d: %s", level, level_names[level - 1]);

  display.display();
}

void draw_game() {
  display.clearDisplay();

  // Subtle corner ticks on Level 1 (Wrap-around)
  if (level == 1) {
    display.drawPixel(0, 0, SSD1306_WHITE);
    display.drawPixel(127, 0, SSD1306_WHITE);
    display.drawPixel(0, 63, SSD1306_WHITE);
    display.drawPixel(127, 63, SSD1306_WHITE);
  }

  // Draw barrier walls (Level 2 & Level 3)
  for (int y = 0; y < GRID_H; y++) {
    for (int x = 0; x < GRID_W; x++) {
      if (is_barrier(x, y)) {
        display.fillRect(x * 8, y * 8, 8, 8, SSD1306_WHITE);
        display.drawPixel(x * 8 + 2, y * 8 + 2, SSD1306_BLACK);
        display.drawPixel(x * 8 + 5, y * 8 + 5, SSD1306_BLACK);
      }
    }
  }

  // Food (filled circle)
  display.fillCircle(food_x * 8 + 4, food_y * 8 + 4, 3, SSD1306_WHITE);

  // Snake segments (walk circular ring buffer)
  int idx = tail_idx;
  for (int i = 0; i < snake_len; i++) {
    int px = snake_x[idx] * 8;
    int py = snake_y[idx] * 8;
    if (i == snake_len - 1) {
      display.fillRect(px + 1, py + 1, 6, 6, SSD1306_WHITE); // Head
    } else {
      display.drawRect(px + 1, py + 1, 6, 6, SSD1306_WHITE); // Body
    }
    idx = (idx + 1) & RING_MASK;
  }

  display.display();
}

void draw_game_over() {
  display.clearDisplay();
  display.drawRect(0, 0, 128, 64, SSD1306_WHITE);
  display.setTextColor(SSD1306_WHITE);
  display.setTextSize(2);
  display.setCursor(10, 6);
  display.println("GAME OVER");

  display.setTextSize(1);
  display.setCursor(12, 29);
  display.printf("Score:%d  Len:%d", score, snake_len);
  display.setCursor(12, 40);
  display.printf("Lvl %d (%s)", level, level_names[level - 1]);
  display.setCursor(12, 52);
  display.println("Press SW -> Menu");
  display.display();
}

void setup() {
  Serial.begin(115200);
  pinMode(SW_PIN, INPUT_PULLUP);
  randomSeed(analogRead(VRX_PIN) + micros());

  int addr = 0;
  if (!findOLED(addr)) {
    while (true) { Serial.println("OLED NOT FOUND!"); delay(1000); }
  }
  display.begin(SSD1306_SWITCHCAPVCC, addr);

  // Title Splash
  display.clearDisplay();
  display.drawRect(0, 0, 128, 64, SSD1306_WHITE);
  display.setTextSize(2);
  display.setTextColor(SSD1306_WHITE);
  display.setCursor(20, 14);
  display.println("SNAKE X");
  display.setCursor(24, 34);
  display.println("RISC-V");
  display.display();
  delay(1500);

  draw_menu();
}

void loop() {
  if (state == STATE_MENU) {
    unsigned long now = millis();
    if (now - last_nav_ms > 220) {
      int x = analogRead(VRX_PIN);
      int y = analogRead(VRY_PIN);

      if (y < LOW_THRESH)       { menu_cursor = (menu_cursor + 2) % 3; last_nav_ms = now; }
      else if (y > HIGH_THRESH) { menu_cursor = (menu_cursor + 1) % 3; last_nav_ms = now; }
      else if (x < LOW_THRESH || x > HIGH_THRESH) {
        if (menu_cursor == 1) speed_idx = (speed_idx + (x > HIGH_THRESH ? 1 : 2)) % 3;
        if (menu_cursor == 2) level = 1 + ((level - 1 + (x > HIGH_THRESH ? 1 : 2)) % 3);
        last_nav_ms = now;
      }
    }

    if (sw_just_pressed()) {
      if (menu_cursor == 0) {
        init_game();
        state = STATE_PLAY;
        draw_game();
        return;
      } else if (menu_cursor == 1) {
        speed_idx = (speed_idx + 1) % 3;
      } else if (menu_cursor == 2) {
        level = (level % 3) + 1;
      }
    }

    draw_menu();
    delay(40);
    return;
  }

  if (state == STATE_PLAY) {
    // Continuous joystick polling (instant response between ticks!)
    read_joystick_game();

    if (millis() - last_step_ms >= (unsigned long)speed_vals[speed_idx]) {
      last_step_ms = millis();
      if (step_frame()) {
        state = STATE_OVER;
        draw_game_over();
        return;
      }
      draw_game();
    }
    delay(10);
    return;
  }

  if (state == STATE_OVER) {
    if (sw_just_pressed()) {
      state = STATE_MENU;
      draw_menu();
      delay(200);
    }
    delay(40);
  }
}
