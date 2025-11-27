import React, { useEffect } from 'react';
import { View, Text, FlatList, StyleSheet, Button, TextInput } from 'react-native';
import { useChatStore } from '../store/useChatStore';
import { BitchatMessage } from '../models/BitchatMessage';

export const ChatScreen = () => {
    const { messages, initServices, addMessage } = useChatStore();
    const [inputText, setInputText] = React.useState('');

    useEffect(() => {
        initServices();
    }, []);

    const handleSend = () => {
        if (!inputText.trim()) return;

        const msg = new BitchatMessage(
            null,
            'Me',
            inputText,
            new Date(),
            false
        );
        addMessage(msg);
        setInputText('');

        // In real app, call service.sendMessage()
    };

    const renderItem = ({ item }: { item: BitchatMessage }) => (
        <View style={styles.messageContainer}>
            <Text style={styles.sender}>{item.sender.substring(0, 8)}</Text>
            <Text style={styles.content}>{item.content}</Text>
        </View>
    );

    return (
        <View style={styles.container}>
            <FlatList
                data={messages}
                renderItem={renderItem}
                keyExtractor={item => item.id}
                style={styles.list}
            />
            <View style={styles.inputContainer}>
                <TextInput
                    style={styles.input}
                    value={inputText}
                    onChangeText={setInputText}
                    placeholder="Type a message..."
                />
                <Button title="Send" onPress={handleSend} />
            </View>
        </View>
    );
};

const styles = StyleSheet.create({
    container: {
        flex: 1,
        backgroundColor: '#f0f0f0',
    },
    list: {
        flex: 1,
        padding: 10,
    },
    messageContainer: {
        backgroundColor: 'white',
        padding: 10,
        borderRadius: 8,
        marginBottom: 8,
    },
    sender: {
        fontWeight: 'bold',
        fontSize: 12,
        color: '#666',
        marginBottom: 4,
    },
    content: {
        fontSize: 16,
    },
    inputContainer: {
        flexDirection: 'row',
        padding: 10,
        backgroundColor: 'white',
        borderTopWidth: 1,
        borderTopColor: '#ccc',
    },
    input: {
        flex: 1,
        marginRight: 10,
        borderWidth: 1,
        borderColor: '#ddd',
        borderRadius: 20,
        paddingHorizontal: 15,
        height: 40,
    },
});
