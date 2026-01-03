import { serve } from "https://deno.land/std@0.168.0/http/server.ts";
import { serveDir } from "https://deno.land/std@0.168.0/http/file_server.ts";

// Types
interface Player {
  id: string;
  name: string;
  phone: string;
  socket: WebSocket;
  roomId: string | null;
  isHost: boolean;
  status: 'online' | 'away' | 'offline';
  joinedAt: number;
}

interface Room {
  id: string;
  name: string;
  gameType: string;
  hostId: string;
  players: string[]; // player IDs
  maxPlayers: number;
  status: 'waiting' | 'playing' | 'finished';
  calledNumbers: number[];
  currentNumber: number | null;
  createdAt: number;
  gameStarted: boolean;
}

interface WebSocketMessage {
  type: string;
  data: any;
  playerId?: string;
  timestamp: number;
}

// State
const players = new Map<string, Player>();
const rooms = new Map<string, Room>();
const playerRooms = new Map<string, string>(); // playerId -> roomId

// Generate unique IDs
function generateId(): string {
  return Math.random().toString(36).substring(2, 15) + 
         Math.random().toString(36).substring(2, 15);
}

// Game board generation functions
function generate75BallBoard(): number[][] {
  const board: number[][] = Array(5).fill(null).map(() => Array(5).fill(0));
  const columnRanges = [
    [1, 15], [16, 30], [31, 45], [46, 60], [61, 75]
  ];
  
  for (let col = 0; col < 5; col++) {
    const [min, max] = columnRanges[col];
    const numbers = new Set<number>();
    while (numbers.size < 5) {
      numbers.add(Math.floor(Math.random() * (max - min + 1)) + min);
    }
    const sortedNumbers = Array.from(numbers).sort((a, b) => a - b);
    
    for (let row = 0; row < 5; row++) {
      board[row][col] = sortedNumbers[row];
    }
  }
  
  // Center is free
  board[2][2] = 0;
  
  return board;
}

function generate90BallBoard(): number[][] {
  const board: number[][] = Array(3).fill(null).map(() => Array(9).fill(0));
  const ranges = [
    [1, 10], [11, 20], [21, 30], [31, 40], [41, 50],
    [51, 60], [61, 70], [71, 80], [81, 90]
  ];
  
  ranges.forEach(([min, max], col) => {
    const numbers = new Set<number>();
    const count = Math.floor(Math.random() * 3) + 1; // 1-3 numbers per column
    
    while (numbers.size < count) {
      numbers.add(Math.floor(Math.random() * (max - min + 1)) + min);
    }
    
    const sortedNumbers = Array.from(numbers).sort((a, b) => a - b);
    const positions = [0, 1, 2].sort(() => Math.random() - 0.5).slice(0, count);
    
    positions.forEach((row, idx) => {
      board[row][col] = sortedNumbers[idx];
    });
  });
  
  return board;
}

function generate30BallBoard(): number[][] {
  const board: number[][] = Array(3).fill(null).map(() => Array(3).fill(0));
  const numbers = new Set<number>();
  
  while (numbers.size < 9) {
    numbers.add(Math.floor(Math.random() * 30) + 1);
  }
  
  const sortedNumbers = Array.from(numbers).sort((a, b) => a - b);
  
  for (let i = 0; i < 9; i++) {
    const row = Math.floor(i / 3);
    const col = i % 3;
    board[row][col] = sortedNumbers[i];
  }
  
  return board;
}

// WebSocket handler
function handleWebSocket(ws: WebSocket, playerId: string) {
  ws.onopen = () => {
    console.log(`Player ${playerId} connected`);
    
    // Send player ID
    ws.send(JSON.stringify({
      type: 'player_id',
      playerId: playerId,
      timestamp: Date.now()
    }));
    
    // Send rooms list
    broadcastRoomsList();
  };
  
  ws.onmessage = (event) => {
    try {
      const message: WebSocketMessage = JSON.parse(event.data);
      handleMessage(ws, playerId, message);
    } catch (error) {
      console.error('Error parsing message:', error);
      ws.send(JSON.stringify({
        type: 'error',
        message: 'Invalid message format',
        timestamp: Date.now()
      }));
    }
  };
  
  ws.onclose = () => {
    console.log(`Player ${playerId} disconnected`);
    
    const player = players.get(playerId);
    if (player) {
      player.status = 'offline';
      player.socket = null as any;
      
      // Notify room if player was in one
      if (player.roomId) {
        const room = rooms.get(player.roomId);
        if (room) {
          // Remove player from room
          room.players = room.players.filter(id => id !== playerId);
          playerRooms.delete(playerId);
          player.roomId = null;
          
          // If host left, assign new host or delete room
          if (room.hostId === playerId && room.players.length > 0) {
            room.hostId = room.players[0];
            const newHost = players.get(room.hostId);
            if (newHost) {
              newHost.isHost = true;
              sendToPlayer(newHost.id, {
                type: 'host_promoted',
                timestamp: Date.now()
              });
            }
          } else if (room.players.length === 0) {
            rooms.delete(room.id);
          }
          
          // Broadcast player left
          broadcastToRoom(room.id, {
            type: 'player_left',
            playerId: playerId,
            timestamp: Date.now()
          });
          
          // Update rooms list for everyone
          broadcastRoomsList();
        }
      }
    }
  };
  
  ws.onerror = (error) => {
    console.error('WebSocket error:', error);
  };
}

// Handle incoming messages
function handleMessage(ws: WebSocket, playerId: string, message: WebSocketMessage) {
  const { type, data } = message;
  const player = players.get(playerId);
  
  switch (type) {
    case 'player_info':
      if (player) {
        player.name = data.name || 'Guest';
        player.phone = data.phone || '0000000000';
        player.status = 'online';
      }
      break;
      
    case 'create_room':
      createRoom(playerId, data);
      break;
      
    case 'join_room':
      joinRoom(playerId, data.roomId);
      break;
      
    case 'leave_room':
      leaveRoom(playerId);
      break;
      
    case 'get_rooms':
      sendRoomsList(playerId);
      break;
      
    case 'call_number':
      if (player?.isHost) {
        callNumber(player.roomId!, data);
      }
      break;
      
    case 'game_start':
      if (player?.isHost) {
        startGame(player.roomId!);
      }
      break;
      
    case 'game_stop':
      if (player?.isHost) {
        stopGame(player.roomId!);
      }
      break;
      
    case 'announce_win':
      announceWin(playerId, data);
      break;
      
    case 'chat_message':
      if (player?.roomId) {
        broadcastToRoom(player.roomId, {
          type: 'chat_message',
          sender: player.name,
          message: data.message,
          timestamp: Date.now()
        });
      }
      break;
  }
}

// Room management
function createRoom(playerId: string, data: any) {
  const player = players.get(playerId);
  if (!player) return;
  
  const roomId = generateId();
  const room: Room = {
    id: roomId,
    name: data.name,
    gameType: data.gameType || '75ball',
    hostId: playerId,
    players: [playerId],
    maxPlayers: data.maxPlayers || 100,
    status: 'waiting',
    calledNumbers: [],
    currentNumber: null,
    createdAt: Date.now(),
    gameStarted: false
  };
  
  rooms.set(roomId, room);
  player.roomId = roomId;
  player.isHost = true;
  playerRooms.set(playerId, roomId);
  
  // Send room created confirmation
  sendToPlayer(playerId, {
    type: 'room_created',
    room: {
      id: roomId,
      name: room.name,
      gameType: room.gameType,
      playerCount: room.players.length,
      maxPlayers: room.maxPlayers,
      status: room.status
    },
    timestamp: Date.now()
  });
  
  // Broadcast updated rooms list
  broadcastRoomsList();
}

function joinRoom(playerId: string, roomId: string) {
  const player = players.get(playerId);
  const room = rooms.get(roomId);
  
  if (!player || !room) {
    sendToPlayer(playerId, {
      type: 'error',
      message: 'Room not found',
      timestamp: Date.now()
    });
    return;
  }
  
  // Leave current room if any
  if (player.roomId) {
    leaveRoom(playerId);
  }
  
  // Check if room is full
  if (room.players.length >= room.maxPlayers) {
    sendToPlayer(playerId, {
      type: 'error',
      message: 'Room is full',
      timestamp: Date.now()
    });
    return;
  }
  
  // Add player to room
  room.players.push(playerId);
  player.roomId = roomId;
  player.isHost = false;
  playerRooms.set(playerId, roomId);
  
  // Send room info to player
  const roomPlayers = room.players.map(id => {
    const p = players.get(id);
    return p ? { id: p.id, name: p.name, status: p.status } : null;
  }).filter(Boolean);
  
  sendToPlayer(playerId, {
    type: 'room_joined',
    room: {
      id: room.id,
      name: room.name,
      gameType: room.gameType,
      playerCount: room.players.length,
      maxPlayers: room.maxPlayers,
      status: room.status
    },
    players: roomPlayers,
    timestamp: Date.now()
  });
  
  // Notify other players in room
  broadcastToRoom(roomId, {
    type: 'player_joined',
    player: { id: player.id, name: player.name, status: player.status },
    timestamp: Date.now()
  }, playerId);
  
  // Broadcast updated rooms list
  broadcastRoomsList();
}

function leaveRoom(playerId: string) {
  const player = players.get(playerId);
  if (!player || !player.roomId) return;
  
  const roomId = player.roomId;
  const room = rooms.get(roomId);
  if (!room) return;
  
  // Remove player from room
  room.players = room.players.filter(id => id !== playerId);
  player.roomId = null;
  player.isHost = false;
  playerRooms.delete(playerId);
  
  // If host left, assign new host or delete room
  if (room.hostId === playerId) {
    if (room.players.length > 0) {
      room.hostId = room.players[0];
      const newHost = players.get(room.hostId);
      if (newHost) {
        newHost.isHost = true;
        sendToPlayer(newHost.id, {
          type: 'host_promoted',
          timestamp: Date.now()
        });
      }
    } else {
      // Delete empty room
      rooms.delete(roomId);
    }
  }
  
  // Notify other players
  broadcastToRoom(roomId, {
    type: 'player_left',
    playerId: playerId,
    timestamp: Date.now()
  });
  
  // Broadcast updated rooms list
  broadcastRoomsList();
}

// Game functions
function callNumber(roomId: string, data: any) {
  const room = rooms.get(roomId);
  if (!room) return;
  
  const { number, display } = data;
  room.calledNumbers.push(number);
  room.currentNumber = number;
  
  broadcastToRoom(roomId, {
    type: 'number_called',
    number: number,
    display: display,
    timestamp: Date.now()
  });
}

function startGame(roomId: string) {
  const room = rooms.get(roomId);
  if (!room) return;
  
  room.status = 'playing';
  room.gameStarted = true;
  room.calledNumbers = [];
  room.currentNumber = null;
  
  broadcastToRoom(roomId, {
    type: 'game_started',
    timestamp: Date.now()
  });
  
  broadcastRoomsList();
}

function stopGame(roomId: string) {
  const room = rooms.get(roomId);
  if (!room) return;
  
  room.status = 'waiting';
  room.gameStarted = false;
  
  broadcastToRoom(roomId, {
    type: 'game_stopped',
    timestamp: Date.now()
  });
  
  broadcastRoomsList();
}

function announceWin(playerId: string, data: any) {
  const player = players.get(playerId);
  if (!player || !player.roomId) return;
  
  const room = rooms.get(player.roomId);
  if (!room) return;
  
  broadcastToRoom(room.id, {
    type: 'winner_announced',
    winner: data.playerName || player.name,
    pattern: data.pattern,
    amount: data.amount,
    timestamp: Date.now()
  });
  
  room.status = 'finished';
  broadcastRoomsList();
}

// Helper functions
function sendToPlayer(playerId: string, message: any) {
  const player = players.get(playerId);
  if (player?.socket && player.socket.readyState === WebSocket.OPEN) {
    player.socket.send(JSON.stringify(message));
  }
}

function broadcastToRoom(roomId: string, message: any, excludePlayerId?: string) {
  const room = rooms.get(roomId);
  if (!room) return;
  
  room.players.forEach(playerId => {
    if (playerId !== excludePlayerId) {
      sendToPlayer(playerId, message);
    }
  });
}

function sendRoomsList(playerId: string) {
  const roomsList = Array.from(rooms.values()).map(room => ({
    id: room.id,
    name: room.name,
    gameType: room.gameType,
    playerCount: room.players.length,
    maxPlayers: room.maxPlayers,
    status: room.status
  }));
  
  sendToPlayer(playerId, {
    type: 'rooms_list',
    rooms: roomsList,
    timestamp: Date.now()
  });
}

function broadcastRoomsList() {
  const roomsList = Array.from(rooms.values()).map(room => ({
    id: room.id,
    name: room.name,
    gameType: room.gameType,
    playerCount: room.players.length,
    maxPlayers: room.maxPlayers,
    status: room.status
  }));
  
  const message = {
    type: 'rooms_list',
    rooms: roomsList,
    timestamp: Date.now()
  };
  
  // Send to all connected players
  players.forEach((player, playerId) => {
    if (player.socket && player.socket.readyState === WebSocket.OPEN) {
      player.socket.send(JSON.stringify(message));
    }
  });
}

// HTTP server
const handler = async (req: Request): Promise<Response> => {
  const url = new URL(req.url);
  
  // WebSocket endpoint
  if (url.pathname === "/ws") {
    if (req.headers.get("upgrade") === "websocket") {
      const { socket, response } = Deno.upgradeWebSocket(req);
      
      const playerId = generateId();
      const player: Player = {
        id: playerId,
        name: 'Guest',
        phone: '0000000000',
        socket: socket,
        roomId: null,
        isHost: false,
        status: 'online',
        joinedAt: Date.now()
      };
      
      players.set(playerId, player);
      
      // Handle WebSocket
      handleWebSocket(socket, playerId);
      
      return response;
    } else {
      return new Response("Expected WebSocket", { status: 400 });
    }
  }
  
  // Serve frontend
  if (url.pathname === "/" || url.pathname === "/index.html") {
    // Read the HTML file
    const htmlContent = await Deno.readTextFile("./bingo.html");
    return new Response(htmlContent, {
      headers: { "Content-Type": "text/html; charset=utf-8" }
    });
  }
  
  // Serve static files
  const fsResponse = serveDir(req, {
    fsRoot: ".",
    showDirListing: true,
    enableCors: true,
  });
  
  return fsResponse;
};

// Start server
const port = 8000;
console.log(`Server running on http://localhost:${port}`);
serve(handler, { port });

// Cleanup inactive rooms every hour
setInterval(() => {
  const now = Date.now();
  const HOUR = 60 * 60 * 1000;
  
  rooms.forEach((room, roomId) => {
    if (room.players.length === 0 && (now - room.createdAt) > HOUR) {
      rooms.delete(roomId);
      console.log(`Cleaned up inactive room: ${roomId}`);
    }
  });
}, 60 * 60 * 1000);